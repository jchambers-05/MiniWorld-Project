# MiniWorld: Recipe & Grocery Manager

A web app that helps college students keep track of the groceries they have,
find recipes they can make with them, avoid their food allergens, and plan
meals for the week.

CS2300 Database Project, Phase 3. Jayla Chambers, Jana Rawashdeh, Mariah Loggins.

## Requirements

| | Version | Notes |
|---|---|---|
| Operating system | Windows 10 or 11 | Developed and tested on Windows 11 |
| Python | 3.10 or newer | Tested with 3.12 |
| PostgreSQL | 13 or newer | Tested with 19. Remember the password you set for the `postgres` user during installation. |

The Python packages (Flask, psycopg, bcrypt and others) are listed in
`requirements.txt` and are installed by the install script.

### Installation

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
copy .env.example .env
```

Open `.env` and set `SECRET_KEY` to any long random string. Then build the
database. psql asks for the `postgres` password:

```powershell
& "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -f miniworld_setup.sql
```

Replace `19` with your PostgreSQL version. `miniworld_setup.sql` creates the
`recipe_app` database login the app uses, the `recipe_manager` database, every
table, constraint and view, and the sample data.

## Running the app

```powershell
.\.venv\Scripts\python.exe main.py
```

Then open <http://127.0.0.1:5000> in a browser. Press Ctrl+C in PowerShell to
stop the app.

## Sample logins

Every sample account's password is `password123`.
| Username | What it shows |
|---|---|
| `alex_pantry` | Well-stocked pantry; can make several recipes right now |
| `blake_allergy` | Allergic to milk and peanuts |
| `casey_expiring` | Items expiring within days, one already expired |
| `dana_planner` | A meal plan and favourite recipes |
| `eli_veggie` | Vegetarian pantry |
| `fatima_nofish` | Allergic to fish and shellfish |
| `gabe_gym` | Large high-protein pantry and two meal plans |
| `hana_lactose` | Allergic to milk |
| `ivan_new` | Brand-new account with an empty inventory |
| `jordan_budget` | Pasta pantry with one expired item |
| `kai_cook` | Salmon and shrimp recipes |
| `lena_student` | Breakfast foods; allergic to tree nuts |

Sample dates are relative to the day the database was built, so "expiring
soon" items stay realistic. Re-run the setup to reset all data.

## Running the tests

The tests use a separate database, `recipe_manager_test`. Build it once:

```powershell
powershell -ExecutionPolicy Bypass -File .\install.ps1 -WithTestDatabase
```

Then run:

```powershell
.\.venv\Scripts\python.exe -m pytest -v
```

## Project layout

| Path | Contents |
|---|---|
| `miniworld_setup.sql` | Creates the database: tables, constraints, views and sample data |
| `install.ps1` | Install script |
| `main.py` | Starts the app |
| `recipe_app/db.py` | Every SQL query the app runs |
| `recipe_app/auth.py` | Register, log in, log out |
| `recipe_app/views.py` | Inventory, recipes, allergies and meal plan pages |
| `recipe_app/templates/` | HTML pages |
| `recipe_app/static/` | Stylesheet |
| `tests/` | Automated tests (pytest) |
| `.env.example` | Template for the `.env` settings file |

## Troubleshooting

| Problem | Fix |
|---|---|
| `running scripts is disabled on this system` | Start the script with `powershell -ExecutionPolicy Bypass -File .\install.ps1`, as shown above. |
| `password authentication failed for user "postgres"` | Use the password you chose when you installed PostgreSQL. |
| `psql was not found` | Install PostgreSQL, or add its `bin` folder (for example `C:\Program Files\PostgreSQL\19\bin`) to your PATH. |
| `relation "user_account" does not exist` | The database setup didn't finish. Run the setup again. If psql stops at a `-- More --` prompt, press Space until it finishes. |
| `KeyError: 'SECRET_KEY'` or `'DATABASE_URL'` | `.env` is missing. Run the install script, or copy `.env.example` to `.env`. |
