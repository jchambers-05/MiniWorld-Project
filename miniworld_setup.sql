-- =====================================================================
-- MiniWorld: Recipe & Grocery Manager -- database setup
--
-- Builds the whole database from nothing: the app's login role, the
-- database, every table, constraint and view, and the sample data.
--
-- Run it as a PostgreSQL superuser (normally "postgres"):
--
--     psql -U postgres -f miniworld_setup.sql
--
-- To build a database with another name (for example the test database):
--
--     psql -U postgres -v dbname=recipe_manager_test -f miniworld_setup.sql

--
-- Sample logins (every account's password is: password123)
--   alex_pantry     well-stocked pantry; can cook several recipes now
--   blake_allergy   allergic to milk and peanuts
--   casey_expiring  items expiring within days, one already expired
--   dana_planner    has a meal plan and favourites
--   eli_veggie      vegetarian pantry
--   fatima_nofish   allergic to fish and shellfish
--   gabe_gym        large high-protein pantry, two meal plans
--   hana_lactose    allergic to milk
--   ivan_new        brand-new account, empty inventory
--   jordan_budget   pasta pantry, one expired item
--   kai_cook        cooks salmon and shrimp
--   lena_student    breakfast foods; allergic to tree nuts
-- =====================================================================

\set ON_ERROR_STOP on
-- don't pause output: quitting a "-- More --" prompt would roll back the whole setup.
\pset pager off

\if :{?dbname}
\else
  \set dbname recipe_manager
\endif

-- 1. Application login role and database
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'recipe_app') THEN
        CREATE ROLE recipe_app LOGIN PASSWORD 'recipe_app_pw';
    END IF;
END $$;

DROP DATABASE IF EXISTS :"dbname" WITH (FORCE);
CREATE DATABASE :"dbname" OWNER recipe_app ENCODING 'UTF8' TEMPLATE template0;

\connect :"dbname"

-- pgcrypto supplies crypt()/gen_salt(), used below to bcrypt-hash the
-- sample passwords. The app itself hashes with Python's bcrypt library.
CREATE EXTENSION IF NOT EXISTS pgcrypto;

-- Everything below is created by, and owned by, the app's role.
SET ROLE recipe_app;

BEGIN;

-- 2. Core entities
CREATE TABLE user_account (
    user_id       integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_name     varchar(100) NOT NULL,
    username      varchar(50)  NOT NULL UNIQUE,
    phone_number  varchar(20),
    password_hash varchar(60)  NOT NULL          -- bcrypt hash, never plain text
);

CREATE TABLE allergen (
    allergen_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name        varchar(50) NOT NULL UNIQUE
);

-- Nutrition values are per ONE base_unit (per gram, per ml, or per item).
CREATE TABLE grocery_item (
    ingredient_id integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    name          varchar(100) NOT NULL UNIQUE,
    food_group    varchar(30)  NOT NULL
                  CHECK (food_group IN ('grain', 'produce', 'dairy', 'protein', 'other')),
    storage_type  varchar(12)  NOT NULL
                  CHECK (storage_type IN ('perishable', 'shelf_safe')),
    base_unit     varchar(10)  NOT NULL CHECK (base_unit IN ('g', 'ml', 'each')),
    calories      numeric(8,3) CHECK (calories >= 0),
    fat           numeric(8,3) CHECK (fat >= 0),
    protein       numeric(8,3) CHECK (protein >= 0),
    carbs         numeric(8,3) CHECK (carbs >= 0),
    -- Targets for the subtype tables' composite foreign keys (section 3).
    UNIQUE (ingredient_id, food_group),
    UNIQUE (ingredient_id, storage_type)
);

CREATE TABLE recipe (
    recipe_id    integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    recipe_name  varchar(150) NOT NULL UNIQUE,
    instructions text         NOT NULL,
    serving_size integer      NOT NULL CHECK (serving_size > 0),
    meal_type    varchar(10)  CHECK (meal_type IN ('breakfast', 'lunch', 'dinner', 'snack'))
);

-- A meal plan covers one week; plan_date is the Monday that starts it.
CREATE TABLE meal_plan (
    plan_id   integer GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
    user_id   integer NOT NULL REFERENCES user_account ON DELETE CASCADE,
    plan_date date    NOT NULL,
    UNIQUE (user_id, plan_date)
);

-- 3. Grocery item subtypes (EER specialization)
--
--   By food group (overlapping, partial): grain, produce, protein, dairy.
--     Items in the 'other' group have no food-group subtype.
--   By storage (disjoint, total):         perishable_item, shelf_safe_item.
--
-- Each subtype row repeats its discriminator in a column that is fixed
-- by a CHECK and is part of a composite foreign key to grocery_item. A
-- subtype row therefore cannot exist for an item of the wrong kind:
-- a dairy row for a grain, or a perishable row for a shelf-safe item.
CREATE TABLE grain (
    ingredient_id integer PRIMARY KEY,
    food_group    varchar(30) NOT NULL DEFAULT 'grain' CHECK (food_group = 'grain'),
    whole_grain   boolean     NOT NULL,
    FOREIGN KEY (ingredient_id, food_group)
        REFERENCES grocery_item (ingredient_id, food_group)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE produce (
    ingredient_id integer PRIMARY KEY,
    food_group    varchar(30) NOT NULL DEFAULT 'produce' CHECK (food_group = 'produce'),
    seasonality   varchar(20) NOT NULL
                  CHECK (seasonality IN ('spring', 'summer', 'fall', 'winter', 'year-round')),
    FOREIGN KEY (ingredient_id, food_group)
        REFERENCES grocery_item (ingredient_id, food_group)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE protein (
    ingredient_id  integer PRIMARY KEY,
    food_group     varchar(30) NOT NULL DEFAULT 'protein' CHECK (food_group = 'protein'),
    protein_source varchar(10) NOT NULL CHECK (protein_source IN ('animal', 'plant')),
    FOREIGN KEY (ingredient_id, food_group)
        REFERENCES grocery_item (ingredient_id, food_group)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE dairy (
    ingredient_id   integer PRIMARY KEY,
    food_group      varchar(30) NOT NULL DEFAULT 'dairy' CHECK (food_group = 'dairy'),
    lactose_content varchar(20) NOT NULL
                    CHECK (lactose_content IN ('none', 'low', 'medium', 'high')),
    FOREIGN KEY (ingredient_id, food_group)
        REFERENCES grocery_item (ingredient_id, food_group)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE perishable_item (
    ingredient_id integer PRIMARY KEY,
    storage_type  varchar(12) NOT NULL DEFAULT 'perishable' CHECK (storage_type = 'perishable'),
    storage_temp  varchar(20) NOT NULL
                  CHECK (storage_temp IN ('room', 'refrigerated', 'frozen')),
    FOREIGN KEY (ingredient_id, storage_type)
        REFERENCES grocery_item (ingredient_id, storage_type)
        ON DELETE CASCADE ON UPDATE CASCADE
);

CREATE TABLE shelf_safe_item (
    ingredient_id   integer PRIMARY KEY,
    storage_type    varchar(12) NOT NULL DEFAULT 'shelf_safe' CHECK (storage_type = 'shelf_safe'),
    shelf_life_days integer     NOT NULL CHECK (shelf_life_days > 0),
    FOREIGN KEY (ingredient_id, storage_type)
        REFERENCES grocery_item (ingredient_id, storage_type)
        ON DELETE CASCADE ON UPDATE CASCADE
);

-- ---------------------------------------------------------------------
-- 4. Relationships (M:N and weak entities)
-- ---------------------------------------------------------------------
CREATE TABLE user_allergen (
    user_id     integer REFERENCES user_account ON DELETE CASCADE,
    allergen_id integer REFERENCES allergen     ON DELETE CASCADE,
    PRIMARY KEY (user_id, allergen_id)
);

CREATE TABLE grocery_item_allergen (
    ingredient_id integer REFERENCES grocery_item ON DELETE CASCADE,
    allergen_id   integer REFERENCES allergen     ON DELETE CASCADE,
    PRIMARY KEY (ingredient_id, allergen_id)
);

-- quantity is in the item's base_unit.
CREATE TABLE user_inventory (
    user_id       integer REFERENCES user_account ON DELETE CASCADE,
    ingredient_id integer REFERENCES grocery_item ON DELETE CASCADE,
    quantity      numeric(10,2) NOT NULL CHECK (quantity >= 0),
    exp_date      date,
    PRIMARY KEY (user_id, ingredient_id)
);

-- quantity is in the item's base_unit.
CREATE TABLE recipe_ingredient (
    recipe_id     integer REFERENCES recipe       ON DELETE CASCADE,
    ingredient_id integer REFERENCES grocery_item ON DELETE RESTRICT,
    quantity      numeric(10,2) NOT NULL CHECK (quantity > 0),
    PRIMARY KEY (recipe_id, ingredient_id)
);

CREATE TABLE user_favorite (
    user_id   integer REFERENCES user_account ON DELETE CASCADE,
    recipe_id integer REFERENCES recipe       ON DELETE CASCADE,
    PRIMARY KEY (user_id, recipe_id)
);

CREATE TABLE user_recipe_rating (
    user_id     integer REFERENCES user_account ON DELETE CASCADE,
    recipe_id   integer REFERENCES recipe       ON DELETE CASCADE,
    rating      integer NOT NULL CHECK (rating BETWEEN 1 AND 5),
    rating_date date    NOT NULL DEFAULT CURRENT_DATE,
    rating_text varchar(250),
    PRIMARY KEY (user_id, recipe_id)
);

-- The same recipe may be planned on several days of one week.
CREATE TABLE meal_plan_recipe (
    plan_id     integer REFERENCES meal_plan ON DELETE CASCADE,
    recipe_id   integer REFERENCES recipe    ON DELETE CASCADE,
    day_of_week varchar(9) NOT NULL
                CHECK (day_of_week IN ('Monday', 'Tuesday', 'Wednesday', 'Thursday',
                                       'Friday', 'Saturday', 'Sunday')),
    PRIMARY KEY (plan_id, recipe_id, day_of_week)
);

-- Indexes for lookups in the reverse direction of the composite keys.
CREATE INDEX recipe_ingredient_ingredient_idx ON recipe_ingredient (ingredient_id);
CREATE INDEX grocery_item_allergen_allergen_idx ON grocery_item_allergen (allergen_id);
CREATE INDEX user_recipe_rating_recipe_idx ON user_recipe_rating (recipe_id);

-- 5. Views (derived data: computed on demand, never stored)

-- Nutrition totals and calories per serving for each recipe.
CREATE VIEW recipe_nutrition AS
SELECT r.recipe_id,
       r.recipe_name,
       r.serving_size,
       COALESCE(SUM(g.calories * ri.quantity), 0) AS total_calories,
       COALESCE(SUM(g.protein  * ri.quantity), 0) AS total_protein,
       COALESCE(SUM(g.fat      * ri.quantity), 0) AS total_fat,
       COALESCE(SUM(g.carbs    * ri.quantity), 0) AS total_carbs,
       ROUND(COALESCE(SUM(g.calories * ri.quantity), 0) / r.serving_size, 1)
           AS calories_per_serving
FROM recipe r
LEFT JOIN recipe_ingredient ri ON ri.recipe_id = r.recipe_id
LEFT JOIN grocery_item g       ON g.ingredient_id = ri.ingredient_id
GROUP BY r.recipe_id, r.recipe_name, r.serving_size;

-- For every user and recipe, the number of ingredients the user is
-- missing: not in their inventory, too little of it, or expired.
CREATE VIEW user_recipe_missing AS
SELECT u.user_id,
       r.recipe_id,
       COUNT(*) AS total_ingredients,
       COUNT(*) FILTER (WHERE inv.quantity IS NULL
                           OR inv.quantity < ri.quantity
                           OR inv.exp_date < CURRENT_DATE) AS missing_count
FROM user_account u
CROSS JOIN recipe r
JOIN recipe_ingredient ri    ON ri.recipe_id = r.recipe_id
LEFT JOIN user_inventory inv ON inv.user_id = u.user_id
                            AND inv.ingredient_id = ri.ingredient_id
GROUP BY u.user_id, r.recipe_id;

-- Recipes each user can make right now (nothing missing).
CREATE VIEW user_available_recipe AS
SELECT user_id, recipe_id
FROM user_recipe_missing
WHERE missing_count = 0;

-- Recipes with no ingredient that contains one of the user's allergens.
CREATE VIEW user_safe_recipe AS
SELECT u.user_id, r.recipe_id
FROM user_account u
CROSS JOIN recipe r
WHERE NOT EXISTS (
    SELECT 1
    FROM recipe_ingredient ri
    JOIN grocery_item_allergen ga ON ga.ingredient_id = ri.ingredient_id
    JOIN user_allergen ua         ON ua.allergen_id = ga.allergen_id
    WHERE ri.recipe_id = r.recipe_id
      AND ua.user_id = u.user_id);

-- Number of recipes in each meal plan.
CREATE VIEW meal_plan_summary AS
SELECT mp.plan_id,
       mp.user_id,
       mp.plan_date,
       COUNT(mpr.recipe_id) AS item_num
FROM meal_plan mp
LEFT JOIN meal_plan_recipe mpr ON mpr.plan_id = mp.plan_id
GROUP BY mp.plan_id, mp.user_id, mp.plan_date;

-- 6. Sample data
--    IDs are given explicitly so that relationship rows are readable;
--    the identity sequences are moved past them at the end.
--    Dates are relative to the day the script runs, so "expiring soon"
--    and "expired" items stay realistic whenever it is run.

INSERT INTO allergen (allergen_id, name) OVERRIDING SYSTEM VALUE VALUES
    (1, 'Peanuts'), (2, 'Milk'), (3, 'Eggs'), (4, 'Soy'), (5, 'Wheat'),
    (6, 'Tree nuts'), (7, 'Shellfish'), (8, 'Fish'), (9, 'Sesame');

INSERT INTO user_account (user_id, user_name, username, phone_number, password_hash)
OVERRIDING SYSTEM VALUE
SELECT id, full_name, uname, phone, crypt('password123', gen_salt('bf', 10))
FROM (VALUES
    (1,  'Alex Rivera',   'alex_pantry',    '555-0101'),
    (2,  'Blake Chen',    'blake_allergy',  NULL),
    (3,  'Casey Morgan',  'casey_expiring', '555-0103'),
    (4,  'Dana Patel',    'dana_planner',   NULL),
    (5,  'Eli Brooks',    'eli_veggie',     '555-0105'),
    (6,  'Fatima Noor',   'fatima_nofish',  '555-0106'),
    (7,  'Gabe Silva',    'gabe_gym',       NULL),
    (8,  'Hana Kim',      'hana_lactose',   '555-0108'),
    (9,  'Ivan Petrov',   'ivan_new',       NULL),
    (10, 'Jordan Lee',    'jordan_budget',  '555-0110'),
    (11, 'Kai Lopez',     'kai_cook',       '555-0111'),
    (12, 'Lena Novak',    'lena_student',   NULL)
) AS u(id, full_name, uname, phone);

--                       id  name                 group      storage       unit    kcal     fat     prot    carbs   (per unit)
INSERT INTO grocery_item (ingredient_id, name, food_group, storage_type, base_unit, calories, fat, protein, carbs)
OVERRIDING SYSTEM VALUE VALUES
    ( 1, 'Chicken breast',    'protein', 'perishable', 'g',     1.650,  0.036,  0.310,  0.000),
    ( 2, 'Eggs',              'protein', 'perishable', 'each', 72.000,  4.800,  6.300,  0.400),
    ( 3, 'Lentils',           'protein', 'shelf_safe', 'g',     3.500,  0.010,  0.250,  0.600),
    ( 4, 'White rice',        'grain',   'shelf_safe', 'g',     3.600,  0.007,  0.071,  0.790),
    ( 5, 'Spaghetti',         'grain',   'shelf_safe', 'g',     3.700,  0.015,  0.130,  0.750),
    ( 6, 'Milk',              'dairy',   'perishable', 'ml',    0.610,  0.033,  0.032,  0.048),
    ( 7, 'Greek yogurt',      'dairy',   'perishable', 'g',     0.970,  0.050,  0.090,  0.040),
    ( 8, 'Cheddar cheese',    'dairy',   'perishable', 'g',     4.030,  0.330,  0.250,  0.013),
    ( 9, 'Spinach',           'produce', 'perishable', 'g',     0.230,  0.004,  0.029,  0.036),
    (10, 'Broccoli',          'produce', 'perishable', 'g',     0.340,  0.004,  0.028,  0.066),
    (11, 'Onion',             'produce', 'perishable', 'each', 44.000,  0.100,  1.200, 10.000),
    (12, 'Soy sauce',         'other',   'shelf_safe', 'ml',    0.530,  0.000,  0.080,  0.050),
    (13, 'Peanut butter',     'other',   'shelf_safe', 'g',     5.880,  0.500,  0.250,  0.200),
    (14, 'Olive oil',         'other',   'shelf_safe', 'ml',    8.800,  1.000,  0.000,  0.000),
    (15, 'Brown rice',        'grain',   'shelf_safe', 'g',     3.700,  0.030,  0.080,  0.770),
    (16, 'Rolled oats',       'grain',   'shelf_safe', 'g',     3.900,  0.070,  0.130,  0.660),
    (17, 'Whole wheat bread', 'grain',   'perishable', 'each', 80.000,  1.000,  4.000, 14.000),
    (18, 'Flour tortillas',   'grain',   'shelf_safe', 'each',140.000,  3.500,  4.000, 24.000),
    (19, 'Quinoa',            'grain',   'shelf_safe', 'g',     3.700,  0.060,  0.140,  0.640),
    (20, 'Banana',            'produce', 'perishable', 'each',105.000,  0.400,  1.300, 27.000),
    (21, 'Apple',             'produce', 'perishable', 'each', 95.000,  0.300,  0.500, 25.000),
    (22, 'Tomato',            'produce', 'perishable', 'each', 22.000,  0.200,  1.100,  4.800),
    (23, 'Bell pepper',       'produce', 'perishable', 'each', 30.000,  0.300,  1.000,  7.000),
    (24, 'Carrot',            'produce', 'perishable', 'each', 25.000,  0.100,  0.600,  6.000),
    (25, 'Garlic clove',      'produce', 'perishable', 'each',  4.500,  0.000,  0.200,  1.000),
    (26, 'Potato',            'produce', 'perishable', 'each',160.000,  0.200,  4.300, 37.000),
    (27, 'Avocado',           'produce', 'perishable', 'each',240.000, 22.000,  3.000, 13.000),
    (28, 'Lemon',             'produce', 'perishable', 'each', 17.000,  0.200,  0.600,  5.400),
    (29, 'Ground beef',       'protein', 'perishable', 'g',     2.500,  0.170,  0.260,  0.000),
    (30, 'Canned tuna',       'protein', 'shelf_safe', 'g',     1.160,  0.008,  0.260,  0.000),
    (31, 'Black beans',       'protein', 'shelf_safe', 'g',     0.910,  0.003,  0.060,  0.160),
    (32, 'Tofu',              'protein', 'perishable', 'g',     0.760,  0.048,  0.080,  0.019),
    (33, 'Salmon fillet',     'protein', 'perishable', 'g',     2.080,  0.130,  0.200,  0.000),
    (34, 'Butter',            'dairy',   'perishable', 'g',     7.170,  0.810,  0.009,  0.001),
    (35, 'Mozzarella',        'dairy',   'perishable', 'g',     2.800,  0.170,  0.280,  0.031),
    (36, 'Lactose-free milk', 'dairy',   'perishable', 'ml',    0.500,  0.020,  0.034,  0.050),
    (37, 'Parmesan',          'dairy',   'perishable', 'g',     4.310,  0.290,  0.380,  0.041),
    (38, 'Canned tomatoes',   'produce', 'shelf_safe', 'g',     0.320,  0.002,  0.016,  0.070),
    (39, 'Marinara sauce',    'other',   'shelf_safe', 'g',     0.500,  0.015,  0.015,  0.080),
    (40, 'Honey',             'other',   'shelf_safe', 'g',     3.040,  0.000,  0.003,  0.820),
    (41, 'Salsa',             'other',   'shelf_safe', 'g',     0.360,  0.002,  0.015,  0.070),
    (42, 'Almonds',           'other',   'shelf_safe', 'g',     5.790,  0.500,  0.210,  0.220),
    (43, 'Shrimp',            'protein', 'perishable', 'g',     0.990,  0.003,  0.240,  0.002),
    (44, 'Granola',           'grain',   'shelf_safe', 'g',     4.700,  0.200,  0.100,  0.640),
    (45, 'Chicken broth',     'other',   'shelf_safe', 'ml',    0.040,  0.001,  0.002,  0.004),
    (46, 'Frozen peas',       'produce', 'perishable', 'g',     0.810,  0.004,  0.054,  0.140);

INSERT INTO grain (ingredient_id, whole_grain) VALUES
    (4, false), (5, false), (15, true), (16, true), (17, true), (18, false),
    (19, true), (44, true);

INSERT INTO produce (ingredient_id, seasonality) VALUES
    (9, 'spring'), (10, 'fall'), (11, 'year-round'), (20, 'year-round'), (21, 'fall'),
    (22, 'summer'), (23, 'summer'), (24, 'year-round'), (25, 'year-round'),
    (26, 'year-round'), (27, 'year-round'), (28, 'winter'), (38, 'year-round'),
    (46, 'year-round');

INSERT INTO protein (ingredient_id, protein_source) VALUES
    (1, 'animal'), (2, 'animal'), (3, 'plant'), (29, 'animal'), (30, 'animal'),
    (31, 'plant'), (32, 'plant'), (33, 'animal'), (43, 'animal');

INSERT INTO dairy (ingredient_id, lactose_content) VALUES
    (6, 'high'), (7, 'low'), (8, 'low'), (34, 'low'), (35, 'medium'),
    (36, 'none'), (37, 'low');

INSERT INTO perishable_item (ingredient_id, storage_temp) VALUES
    (1, 'refrigerated'), (2, 'refrigerated'), (6, 'refrigerated'), (7, 'refrigerated'),
    (8, 'refrigerated'), (9, 'refrigerated'), (10, 'refrigerated'), (11, 'room'),
    (17, 'room'), (20, 'room'), (21, 'refrigerated'), (22, 'room'),
    (23, 'refrigerated'), (24, 'refrigerated'), (25, 'room'), (26, 'room'),
    (27, 'room'), (28, 'room'), (29, 'refrigerated'), (32, 'refrigerated'),
    (33, 'refrigerated'), (34, 'refrigerated'), (35, 'refrigerated'),
    (36, 'refrigerated'), (37, 'refrigerated'), (43, 'frozen'), (46, 'frozen');

INSERT INTO shelf_safe_item (ingredient_id, shelf_life_days) VALUES
    (3, 365), (4, 730), (5, 730), (12, 730), (13, 180), (14, 540), (15, 180),
    (16, 365), (18, 30), (19, 730), (30, 1095), (31, 1095), (38, 730),
    (39, 365), (40, 1825), (41, 365), (42, 270), (44, 180), (45, 365);

INSERT INTO grocery_item_allergen (ingredient_id, allergen_id) VALUES
    (13, 1),                                          -- peanut butter: peanuts
    (6, 2), (7, 2), (8, 2), (34, 2), (35, 2), (36, 2), (37, 2),  -- dairy: milk
    (2, 3),                                           -- eggs
    (12, 4), (32, 4),                                 -- soy sauce, tofu: soy
    (5, 5), (12, 5), (17, 5), (18, 5),                -- wheat
    (42, 6), (44, 6),                                 -- almonds, granola: tree nuts
    (43, 7),                                          -- shrimp: shellfish
    (30, 8), (33, 8);                                 -- tuna, salmon: fish

INSERT INTO user_allergen (user_id, allergen_id) VALUES
    (2, 1), (2, 2),          -- blake: peanuts, milk
    (6, 7), (6, 8),          -- fatima: shellfish, fish
    (8, 2),                  -- hana: milk
    (12, 6);                 -- lena: tree nuts

INSERT INTO recipe (recipe_id, recipe_name, instructions, serving_size, meal_type)
OVERRIDING SYSTEM VALUE VALUES
    (1, 'Egg Fried Rice',
        E'Cook rice and let it cool.\nFry onion in oil, add rice, push aside and scramble eggs.\nToss with soy sauce.',
        2, 'dinner'),
    (2, 'Chicken Broccoli Stir-Fry',
        E'Slice and sear chicken.\nAdd broccoli and soy sauce, stir-fry 5 minutes.\nServe over rice.',
        2, 'dinner'),
    (3, 'Cheesy Scrambled Eggs',
        E'Whisk eggs with milk.\nCook gently, fold in cheddar.',
        1, 'breakfast'),
    (4, 'Lentil Soup',
        E'Sweat onion in oil.\nAdd lentils and water, simmer 25 minutes.\nStir in spinach.',
        4, 'lunch'),
    (5, 'Peanut Noodles',
        E'Boil spaghetti.\nWhisk peanut butter with soy sauce and hot water.\nToss together.',
        2, 'dinner'),
    (6, 'Overnight Oats',
        E'Stir oats and milk together in a jar.\nTop with sliced banana and honey.\nRefrigerate overnight.',
        1, 'breakfast'),
    (7, 'Banana Peanut Butter Toast',
        E'Toast the bread.\nSpread with peanut butter.\nTop with banana slices.',
        1, 'breakfast'),
    (8, 'Black Bean Quesadillas',
        E'Mash the beans lightly.\nSpread beans and cheddar over one half of each tortilla, fold.\nCook 3 minutes per side, serve with salsa.',
        2, 'lunch'),
    (9, 'Tuna Salad Wrap',
        E'Drain the tuna and mix with lemon juice.\nDice the tomato.\nRoll tuna and tomato in the tortilla.',
        1, 'lunch'),
    (10, 'Spaghetti Marinara',
        E'Boil spaghetti.\nWarm marinara with minced garlic for 10 minutes.\nToss with pasta, top with parmesan.',
        3, 'dinner'),
    (11, 'Beef Tacos',
        E'Brown the beef, breaking it up.\nWarm the tortillas.\nFill with beef, diced tomato, cheddar and salsa.',
        3, 'dinner'),
    (12, 'Garlic Butter Salmon',
        E'Melt butter with minced garlic.\nSear salmon 4 minutes per side, spooning butter over it.\nFinish with lemon juice.',
        2, 'dinner'),
    (13, 'Tofu Veggie Stir-Fry',
        E'Cook brown rice.\nPress and cube tofu, fry until golden.\nAdd sliced pepper and broccoli, then soy sauce. Serve over rice.',
        2, 'dinner'),
    (14, 'Shrimp Fried Rice',
        E'Cook rice and let it cool.\nFry shrimp in oil, set aside.\nFry rice with peas, scramble in eggs, add shrimp and soy sauce.',
        2, 'dinner'),
    (15, 'Caprese Avocado Toast',
        E'Toast the bread.\nMash avocado onto the toast.\nTop with sliced tomato and mozzarella.',
        1, 'breakfast'),
    (16, 'Yogurt Granola Parfait',
        E'Layer yogurt and granola in a glass.\nDrizzle with honey.',
        1, 'snack'),
    (17, 'Roasted Potatoes and Carrots',
        E'Heat oven to 220 C.\nChop potatoes and carrots, toss with oil and garlic.\nRoast 35 minutes, turning once.',
        4, 'lunch'),
    (18, 'Quinoa Veggie Bowl',
        E'Cook quinoa.\nWarm black beans.\nTop quinoa with beans, diced pepper and avocado; squeeze lemon over.',
        2, 'lunch'),
    (19, 'Apple Almond Snack Plate',
        E'Slice the apple.\nServe with almonds.',
        1, 'snack'),
    (20, 'Chicken Noodle Soup',
        E'Simmer chicken in broth 20 minutes, then shred it.\nAdd sliced carrot, onion and broken spaghetti.\nSimmer 10 more minutes.',
        4, 'dinner');

INSERT INTO recipe_ingredient (recipe_id, ingredient_id, quantity) VALUES
    (1, 14, 10), (1, 12, 15), (1, 11, 1), (1, 4, 200), (1, 2, 2),
    (2, 12, 20), (2, 10, 200), (2, 4, 150), (2, 1, 300),
    (3, 8, 30), (3, 6, 30), (3, 2, 3),
    (4, 14, 15), (4, 11, 1), (4, 9, 100), (4, 3, 200),
    (5, 13, 40), (5, 12, 20), (5, 5, 200),
    (6, 16, 50), (6, 6, 120), (6, 20, 1), (6, 40, 10),
    (7, 17, 2), (7, 13, 30), (7, 20, 1),
    (8, 18, 2), (8, 31, 200), (8, 8, 60), (8, 41, 60),
    (9, 30, 120), (9, 18, 1), (9, 22, 1), (9, 28, 0.5),
    (10, 5, 300), (10, 39, 400), (10, 25, 2), (10, 37, 30),
    (11, 29, 450), (11, 18, 6), (11, 22, 2), (11, 8, 60), (11, 41, 90),
    (12, 33, 300), (12, 34, 20), (12, 25, 3), (12, 28, 1),
    (13, 32, 300), (13, 23, 1), (13, 10, 150), (13, 12, 30), (13, 15, 150),
    (14, 43, 200), (14, 4, 200), (14, 46, 80), (14, 2, 2), (14, 12, 20), (14, 14, 10),
    (15, 17, 2), (15, 27, 1), (15, 22, 1), (15, 35, 30),
    (16, 7, 170), (16, 44, 40), (16, 40, 10),
    (17, 26, 4), (17, 24, 3), (17, 14, 20), (17, 25, 2),
    (18, 19, 150), (18, 31, 150), (18, 23, 1), (18, 27, 1), (18, 28, 1),
    (19, 21, 1), (19, 42, 30),
    (20, 1, 300), (20, 5, 100), (20, 24, 2), (20, 11, 1), (20, 45, 1000);

-- exp_date offsets are days from today; NULL means no best-by date.
INSERT INTO user_inventory (user_id, ingredient_id, quantity, exp_date)
SELECT u, i, q, CURRENT_DATE + d
FROM (VALUES
    -- 1 alex_pantry
    (1, 1, 600, 3), (1, 2, 12, 10), (1, 4, 1000, NULL), (1, 6, 1000, 6),
    (1, 8, 200, 20), (1, 10, 400, 5), (1, 11, 3, 14), (1, 12, 250, NULL),
    (1, 14, 500, NULL),
    -- 2 blake_allergy
    (2, 2, 6, 7), (2, 5, 500, NULL), (2, 9, 200, 4), (2, 12, 100, NULL),
    -- 3 casey_expiring
    (3, 1, 500, 1), (3, 2, 12, 8), (3, 6, 1000, 1), (3, 7, 200, -1), (3, 9, 150, 2),
    -- 4 dana_planner
    (4, 3, 500, NULL), (4, 11, 2, 10), (4, 14, 250, NULL),
    -- 5 eli_veggie
    (5, 10, 200, 4), (5, 12, 150, NULL), (5, 15, 1000, NULL), (5, 19, 500, NULL),
    (5, 23, 2, 5), (5, 27, 2, 3), (5, 28, 3, 12), (5, 31, 800, NULL), (5, 32, 400, 6),
    -- 6 fatima_nofish
    (6, 2, 6, 9), (6, 4, 1000, NULL), (6, 12, 100, NULL), (6, 14, 200, NULL),
    (6, 18, 8, 20), (6, 22, 3, 4), (6, 29, 500, 2), (6, 41, 200, NULL), (6, 46, 300, 60),
    -- 7 gabe_gym
    (7, 1, 1200, 4), (7, 2, 30, 12), (7, 4, 2000, NULL), (7, 6, 2000, 7),
    (7, 10, 500, 5), (7, 12, 200, NULL), (7, 13, 500, NULL), (7, 16, 1000, NULL),
    (7, 17, 10, 4), (7, 20, 6, 3), (7, 40, 300, NULL),
    -- 8 hana_lactose
    (8, 16, 500, NULL), (8, 20, 3, 2), (8, 21, 4, 14), (8, 32, 300, 5),
    (8, 36, 1000, 9), (8, 40, 200, NULL), (8, 42, 200, NULL),
    -- 9 ivan_new: empty on purpose
    -- 10 jordan_budget
    (10, 5, 1000, NULL), (10, 18, 4, 10), (10, 22, 1, -2), (10, 25, 8, 30),
    (10, 28, 1, 7), (10, 30, 360, NULL), (10, 37, 100, 25), (10, 39, 600, NULL),
    -- 11 kai_cook
    (11, 4, 500, NULL), (11, 14, 500, NULL), (11, 24, 5, 12), (11, 25, 10, 30),
    (11, 26, 6, 20), (11, 28, 2, 10), (11, 33, 400, 1), (11, 34, 250, 30),
    (11, 43, 300, 90),
    -- 12 lena_student
    (12, 7, 500, 4), (12, 17, 4, 3), (12, 22, 2, 5), (12, 27, 1, 1),
    (12, 35, 125, 6), (12, 40, 100, NULL), (12, 44, 300, NULL)
) AS v(u, i, q, d);

INSERT INTO user_favorite (user_id, recipe_id) VALUES
    (1, 2), (1, 3), (3, 3), (4, 1), (4, 4), (5, 13), (5, 18), (6, 11),
    (7, 2), (7, 6), (7, 7), (8, 19), (10, 10), (11, 12), (11, 17),
    (12, 15), (12, 16);

INSERT INTO user_recipe_rating (user_id, recipe_id, rating, rating_date, rating_text)
SELECT u, r, s, CURRENT_DATE - d, t
FROM (VALUES
    (4, 1, 5,  3, 'Quick and filling.'),
    (1, 1, 4,  2, NULL),
    (4, 4, 4,  6, 'Easy weeknight meal.'),
    (1, 4, 5,  9, 'Great for meal prep.'),
    (1, 2, 4, 14, 'Great with extra broccoli.'),
    (2, 13, 3, 6, 'Okay, needed more flavour.'),
    (3, 3, 5,  9, 'Ready in 5 minutes.'),
    (5, 18, 5, 6, 'Colourful and filling.'),
    (5, 13, 4, 3, 'Needs more sauce.'),
    (6, 11, 4, 3, 'Everyone loved it.'),
    (7, 2, 5, 10, 'High protein and cheap.'),
    (7, 6, 4,  2, NULL),
    (7, 7, 5,  1, 'Perfect before the gym.'),
    (8, 19, 5, 1, NULL),
    (10, 10, 4, 8, 'Cheap and easy.'),
    (10, 9, 3,  4, 'A bit dry.'),
    (11, 12, 5, 5, 'Restaurant quality.'),
    (11, 17, 4, 12, NULL),
    (12, 15, 5, 2, 'My go-to breakfast.'),
    (12, 16, 4, 7, 'Sweet but good.')
) AS v(u, r, s, d, t);

-- Meal plans start on this week's Monday (or next week's, offset 7).
INSERT INTO meal_plan (plan_id, user_id, plan_date) OVERRIDING SYSTEM VALUE
SELECT p, u, date_trunc('week', CURRENT_DATE)::date + w
FROM (VALUES
    (1, 4, 0),    -- dana, this week
    (2, 7, 0),    -- gabe, this week
    (3, 7, 7),    -- gabe, next week
    (4, 11, 0),   -- kai, this week
    (5, 12, 0)    -- lena, this week
) AS v(p, u, w);

INSERT INTO meal_plan_recipe (plan_id, recipe_id, day_of_week) VALUES
    (1, 1, 'Monday'), (1, 4, 'Wednesday'), (1, 1, 'Saturday'),
    (2, 2, 'Monday'), (2, 6, 'Tuesday'), (2, 2, 'Thursday'), (2, 7, 'Friday'),
    (3, 1, 'Monday'),
    (4, 12, 'Tuesday'), (4, 17, 'Tuesday'), (4, 14, 'Sunday'),
    (5, 15, 'Monday'), (5, 16, 'Wednesday'), (5, 15, 'Friday');

-- Move each identity sequence past the explicit IDs used above.
SELECT setval(pg_get_serial_sequence('user_account', 'user_id'),       (SELECT MAX(user_id) FROM user_account));
SELECT setval(pg_get_serial_sequence('allergen', 'allergen_id'),       (SELECT MAX(allergen_id) FROM allergen));
SELECT setval(pg_get_serial_sequence('grocery_item', 'ingredient_id'), (SELECT MAX(ingredient_id) FROM grocery_item));
SELECT setval(pg_get_serial_sequence('recipe', 'recipe_id'),           (SELECT MAX(recipe_id) FROM recipe));
SELECT setval(pg_get_serial_sequence('meal_plan', 'plan_id'),          (SELECT MAX(plan_id) FROM meal_plan));

COMMIT;

RESET ROLE;
\echo 'MiniWorld database ready. Sample logins use the password: password123'
