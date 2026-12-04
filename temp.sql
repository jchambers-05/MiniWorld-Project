-- UNIT CONVENTION: all quantities are in the grocery item's base_unit
-- (g, ml, each). Nutrition values are per ONE base_unit, so
-- recipe calories = SUM(calories * quantity).

CREATE TABLE user_account (
	user_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	user_name VARCHAR(100) NOT NULL,
	username VARCHAR(50) NOT NULL UNIQUE,
	-- password_hash VARCHAR(60)  -- later, if login is added (bcrypt in Python)
	phone_number VARCHAR(20)
);

CREATE TABLE allergen (
	allergen_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	name VARCHAR(50) NOT NULL UNIQUE
);

CREATE TABLE grocery_item (
	ingredient_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	name VARCHAR(100) NOT NULL UNIQUE,
	food_group VARCHAR(30) NOT NULL
		CHECK (food_group IN ('grain', 'produce', 'dairy', 'protein', 'other')),
	storage_type VARCHAR(12) NOT NULL
		CHECK (storage_type IN ('perishable', 'shelf_safe')),
	base_unit VARCHAR(10) NOT NULL
		CHECK (base_unit IN ('g', 'ml', 'each')),
	calories NUMERIC(8,3) CHECK (calories >= 0),
	fat      NUMERIC(8,3) CHECK (fat >= 0),
	protein  NUMERIC(8,3) CHECK (protein >= 0),
	carbs    NUMERIC(8,3) CHECK (carbs >= 0)
);

-- RECIPE has no calories column: it is derived (recipe_nutrition view)
CREATE TABLE recipe (
	recipe_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	recipe_name VARCHAR(150) NOT NULL UNIQUE,
	instructions TEXT NOT NULL,
	serving_size INT NOT NULL CHECK (serving_size > 0)
);

-- PLANS (1:N, total participation) = user_id NOT NULL
-- item_num is derived in the meal_plan_summary view
CREATE TABLE meal_plan (
	plan_id INT GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
	user_id INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
	plan_date DATE NOT NULL,
	UNIQUE (user_id, plan_date)
);

-- RELATIONSHIP TABLES
-- PK = pair of FKs; CASCADE removes children with the parent;
-- RESTRICT blocks deleting an ingredient a recipe still uses.

CREATE TABLE user_allergen (
	user_id INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
	allergen_id INT NOT NULL REFERENCES allergen(allergen_id) ON DELETE CASCADE,
	PRIMARY KEY (user_id, allergen_id)
);

CREATE TABLE grocery_item_allergen (
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id) ON DELETE CASCADE,
	allergen_id INT NOT NULL REFERENCES allergen(allergen_id) ON DELETE CASCADE,
	PRIMARY KEY (ingredient_id, allergen_id)
);

CREATE TABLE user_inventory (
	user_id INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id) ON DELETE CASCADE,
	quantity NUMERIC(10,2) NOT NULL CHECK (quantity >= 0),
	exp_date DATE,
	PRIMARY KEY (user_id, ingredient_id)
);

CREATE TABLE recipe_ingredient (
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id) ON DELETE CASCADE,
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id) ON DELETE RESTRICT,
	quantity NUMERIC(10,2) NOT NULL CHECK (quantity > 0),
	PRIMARY KEY (recipe_id, ingredient_id)
);

CREATE TABLE user_favorite (
	user_id INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id) ON DELETE CASCADE,
	PRIMARY KEY (user_id, recipe_id)
);

CREATE TABLE user_recipe_rating (
	user_id INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id) ON DELETE CASCADE,
	rating INT NOT NULL CHECK (rating BETWEEN 1 AND 5),
	rating_date DATE NOT NULL DEFAULT CURRENT_DATE,
	rating_text VARCHAR(250),
	PRIMARY KEY (user_id, recipe_id)
);

CREATE TABLE meal_plan_recipe (
	plan_id INT NOT NULL REFERENCES meal_plan(plan_id) ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id) ON DELETE CASCADE,
	PRIMARY KEY (plan_id, recipe_id)
);

-- VIEWS
CREATE VIEW recipe_nutrition AS
SELECT r.recipe_id, r.recipe_name, r.serving_size,
	COALESCE(SUM(g.calories * ri.quantity), 0) AS total_calories,
	COALESCE(SUM(g.protein  * ri.quantity), 0) AS total_protein,
	COALESCE(SUM(g.fat      * ri.quantity), 0) AS total_fat,
	COALESCE(SUM(g.carbs    * ri.quantity), 0) AS total_carbs,
	ROUND(COALESCE(SUM(g.calories * ri.quantity), 0) / r.serving_size, 1) AS calories_per_serving
FROM recipe r
LEFT JOIN recipe_ingredient ri ON ri.recipe_id = r.recipe_id
LEFT JOIN grocery_item g       ON g.ingredient_id = ri.ingredient_id
GROUP BY r.recipe_id, r.recipe_name, r.serving_size;

CREATE VIEW meal_plan_summary AS
SELECT mp.plan_id, mp.user_id, mp.plan_date,
	COUNT(mpr.recipe_id) AS item_num
FROM meal_plan mp
LEFT JOIN meal_plan_recipe mpr ON mpr.plan_id = mp.plan_id
GROUP BY mp.plan_id, mp.user_id, mp.plan_date;

-- recipes without the user's allergens
CREATE VIEW user_safe_recipe AS
SELECT u.user_id, r.recipe_id
FROM user_account u CROSS JOIN recipe r
WHERE NOT EXISTS (
	SELECT 1
	FROM recipe_ingredient ri
	JOIN grocery_item_allergen ga ON ga.ingredient_id = ri.ingredient_id
	JOIN user_allergen ua         ON ua.allergen_id = ga.allergen_id
	WHERE ri.recipe_id = r.recipe_id
	  AND ua.user_id = u.user_id);

-- recipes the user has enough unexpired ingredients for
CREATE VIEW user_available_recipe AS
SELECT u.user_id, r.recipe_id
FROM user_account u CROSS JOIN recipe r
WHERE EXISTS (SELECT 1 FROM recipe_ingredient x WHERE x.recipe_id = r.recipe_id)
  AND NOT EXISTS (
	SELECT 1
	FROM recipe_ingredient ri
	LEFT JOIN user_inventory inv
	       ON inv.ingredient_id = ri.ingredient_id
	      AND inv.user_id = u.user_id
	WHERE ri.recipe_id = r.recipe_id
	  AND (inv.quantity IS NULL
	       OR inv.quantity < ri.quantity
	       OR inv.exp_date < CURRENT_DATE));

-- APP PERMISSIONS (needs the recipe_app role from Part A)
GRANT CONNECT ON DATABASE recipe_manager TO recipe_app;
GRANT USAGE ON SCHEMA public TO recipe_app;
GRANT SELECT, INSERT, UPDATE, DELETE ON ALL TABLES IN SCHEMA public TO recipe_app;
GRANT USAGE, SELECT ON ALL SEQUENCES IN SCHEMA public TO recipe_app;
