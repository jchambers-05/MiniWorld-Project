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