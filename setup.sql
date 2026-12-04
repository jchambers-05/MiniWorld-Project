DO $$
BEGIN
    IF NOT EXISTS (SELECT FROM pg_roles WHERE rolname = 'recipe_app') THEN
        CREATE ROLE recipe_app LOGIN PASSWORD 'recipe_app_pw';
    END IF;
END
$$;
