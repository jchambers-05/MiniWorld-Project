# MiniWorld: Recipe & Grocery Manager

A web app that helps college students keep track of the groceries they have,
find recipes they can cook with them, avoid their food allergens, and use up
food before it expires.

CS2300 Database Project, Phase 3. Jayla Chambers, Jana Rawashdeh, Mariah Loggins.

Built with PostgreSQL (database), Python and Flask (web server), and plain
HTML and CSS (pages).

## Requirements

| | Version | Notes |
|---|---|---|
| Operating system | Windows 10 or 11 | Developed and tested on Windows 11 |
| Python | 3.10 or newer | Download from python.org |
| PostgreSQL | 13 or newer | Tested with 19. Remember the password you set for the `postgres` user during installation. |

The Python packages (Flask, psycopg2-binary, python-dotenv) are listed in
`requirements.txt` and are installed in step 2 below.

## Installation

Run every command in PowerShell, from the project folder (the folder that
contains `main.py` and `miniworld_setup.sql`).

### 1. Check that PostgreSQL is running

PostgreSQL normally starts automatically with Windows. If step 3 says
"connection refused", open the **Services** app, find `postgresql-x64-19`
(the number is your version), and click **Start**.

### 2. Install the Python packages and create the settings file

```powershell
python -m venv .venv
.\.venv\Scripts\python.exe -m pip install -r requirements.txt
copy .env.example .env
```

Open `.env` in a text editor and replace `change-me` after `SECRET_KEY=` with
any long random string, with no quotation marks. To generate one, run:

```powershell
python -c "import secrets; print(secrets.token_hex(32))"
```

Leave the `DATABASE_URL` line as it is. It uses the app login that the
database setup file creates.

### 3. Build the database

```powershell
& "C:\Program Files\PostgreSQL\19\bin\psql.exe" -U postgres -d postgres -f miniworld_setup.sql
```

Change `19` to your PostgreSQL version. When it asks for a password, type the
`postgres` password you chose when installing PostgreSQL (nothing appears on
screen as you type; press Enter).

`miniworld_setup.sql` is the only database file. It creates the
`recipe_app` database login the app uses, the `recipe_manager` database, every
table, constraint, trigger, view and function, and the sample data. It can be
run again at any time: it **deletes and rebuilds** `recipe_manager`, which
resets all data to the original sample data.

## Running the app

```powershell
.\.venv\Scripts\python.exe main.py
```

Open <http://127.0.0.1:5000> in a browser. Press Ctrl+C in PowerShell to stop
the app. You do not need pgAdmin open; only the PostgreSQL service must be
running.

## Sample logins
Every sample account's password is `password123`. You can also create your own
account with **Create an account** on the login page.

| Username | What it shows |
|---|---|
| `joe_pantry` | Well-stocked pantry; can cook several recipes right now |
| `adrian_allergy` | Allergic to peanuts and milk |
| `peter_expiring` | Groceries about to expire, and one already expired |
| `lola_planner` | Favorite recipes, ratings and reviews |
