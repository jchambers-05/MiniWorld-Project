------------------------------------------------------------------------

-- Recipe & Grocery Management Database
-- HOW TO RUN (as a PostgreSQL superuser, "postgres") 

DROP DATABASE IF EXISTS recipe_manager;
CREATE DATABASE recipe_manager;

/*
DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'recipe_app') THEN
        CREATE ROLE recipe_app LOGIN PASSWORD 'recipe_app_pw';
    END IF;
END
$$;
*/

CREATE TABLE user_account (
	user_id INT PRIMARY KEY,
	user_name VARCHAR(100) NOT NULL, 
	usernmae VARCHAR(50) NOT NULL UNIQUE,
	--unsure how password hashing works? 
	--password_hash VARCHAR(100) NOT NULL, --bcrypt hash, never the password
	phone_number VARCHAR(20)
);

CREATE TABLE allergen(
	allergen_id INT PRIMARY KEY,
	name VARCHAR(50) NOT NULL UNIQUE
);

-- adding base_unit 
-- nutirtion values are not "per ONE base_unit" (per gram, per ml, or per single item)
-- making recipe calories a plaing SUM (calories*quantity))


CREATE TABLE grocery_item (
	ingredient_id INT PRIMARY KEY,
	
	name VARCHAR(100) NOT NULL UNIQUE,
	
	food_group VARCHAR(30) NOT NULL 
		CHECK (food_group IN ('grain', 'produce', 'dairy', 'other')),
		
	storage_type VARCHAR(12) NOT NULL
		CHECK (storage_type IN ('perishable', 'shelf_safe')),
		
	base_unit VARCHAR(29) NOT NULL,  --g, ml, each
	
	calories INT CHECK (calories >= 0), 
	
	fat INT CHECK (fat >= 0), 
	
	protein INT CHECK (protein >= 0), 
	
	carbs INT CHECK (carbs >= 0)
);


-- RECIPE has no calories column: it is reivers 
CREATE TABLE recipe (
	recipe_id INT PRIMARY KEY,
	recipe_name VARCHAR(150) NOT NULL UNIQUE, 
	instructions TEXT NOT NULL, 
	serving_size INT NOT NULL
	-- not including meal type
);


-- MEAL PLAN
-- PLANS (1:N) is just the user_id FK NOT NULL = total
-- item_num is kept from diagram , meaning its "num of meals in plan "
CREATE TABLE meal_plan (
	plan_id INT PRIMARY KEY,
	user_id INT REFERENCES user_account(user_id) ON DELETE CASCADE, --FK
	plan_date DATE NOT NULL, 
	item_num INT CHECK (item_num >= 0)
);

-- RELATIONSHIP TABLES


-- each ones primary key is the pair of FK so the same pair
-- can only appear once. on delete cascade removes the rows if 
-- a parents is deleted; RESTRICT blocks deleting an ingredient thats
-- still used

-- ALERGIC TO 
CREATE TABLE user_allergen (
    user_id      INT NOT NULL REFERENCES user_account(user_id) ON DELETE CASCADE,
    allergen_id  INT NOT NULL REFERENCES allergen(allergen_id) ON DELETE CASCADE,
    PRIMARY KEY (user_id, allergen_id)
);

-- WORKING UP TO HERE

-- grocery_item_allergen *
-- user_inventory *
-- recipe_ingredient
-- user_favorite
-- user_recipe_rating

CREATE TABLE grocery_item_allergen(
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id)
		ON DELETE CASCADE,
	allergen_id INT NOT NULL REFERENCES allergen(allergen_id)
		ON DELETE CASCADE,
	PRIMARY KEY (ingredient_id, allergen_id)
);


CREATE TABLE user_inventory(
	user_id INT NOT NULL REFERENCES user_account(user_id)
		ON DELETE CASCADE,
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id)
		ON DELETE CASCADE,
	quantity INT NOT NULL CHECK (quantity >= 0),
	unit INT NOT NULL,
	exp_date DATE,
	PRIMARY KEY (user_id, ingredient_id)
);

-- which ingredient and how much for a recipe 
-- CREATE TABLE recipe_ingredient ();


-- creating table for ingreidents required for a recipe 
CREATE TABLE recipe_ingredient(
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id) 
		ON DELETE CASCADE,
	ingredient_id INT NOT NULL REFERENCES grocery_item(ingredient_id)
		ON DELETE CASCADE, 
	quantity INT NOT NULL, --CHECK (quanity > 0),
	unit VARCHAR (20), 
	PRIMARY KEY (recipe_id, ingredient_id)
); 

-- MAKE SURE TO ADD UNIT BACK 

CREATE TABLE user_favorite(
	user_id INT NOT NULL REFERENCES user_account(user_id)
		ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id)
		ON DELETE CASCADE, 
	PRIMARY KEY (user_id, recipe_id)
);



CREATE TABLE user_recipe_rating(
	user_id INT NOT NULL REFERENCES user_account(user_id)
		ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id)
		ON DELETE CASCADE,
	rating INT NOT NULL,  -- CHECK (rating >=1 AND rating <= 5) , 
	rating_date DATE NOT NULL, 
	rating_text VARCHAR(250),
	PRIMARY KEY (user_id, recipe_id)
);


CREATE TABLE meal_plan_recipe(
	plan_id INT NOT NULL REFERENCES meal_plan(plan_id)
		ON DELETE CASCADE,
	recipe_id INT NOT NULL REFERENCES recipe(recipe_id)
		ON DELETE CASCADE,
	-- day of week add later possible
	PRIMARY KEY (plan_id, recipe_id)
);
