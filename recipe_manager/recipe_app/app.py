"""Recipe & Grocery Manager -- Flask web app (CS2300 Phase 3).

How this file fits the project:
    browser  <->  recipe_app/app.py (this file)  <->  PostgreSQL (built by miniworld_setup.sql)

Each @app.route below is one function from the Application Program
Design section. It checks the request, runs SQL, and renders a page.
Every query is limited to the logged-in user's user_id, so one student
can never see or change another student's data.

Run it with:   python main.py      then open  http://127.0.0.1:5000
"""
import os
import re
import secrets
from pathlib import Path
from datetime import date
from decimal import Decimal, InvalidOperation
from functools import wraps

import psycopg2
import psycopg2.extras
from flask import (Flask, abort, flash, g, redirect, render_template,
                   request, session, url_for)

# Settings come from the .env file in the project folder (see .env.example).
try:
    from dotenv import load_dotenv
    load_dotenv(Path(__file__).resolve().parent.parent / ".env")
except ImportError:      # python-dotenv not installed: use real environment variables
    pass

# The app connects as the limited login "recipe_app" that miniworld_setup.sql creates. 
DATABASE_URL = os.environ.get(
    "DATABASE_URL",
    "postgresql://recipe_app:recipe_app_pw@localhost:5432/recipe_manager")
SECRET_KEY = os.environ.get("SECRET_KEY", "dev-secret-change-me")
SHOW_DEMO_HINT = True    # list the demo usernames on the login page

app = Flask(__name__)
app.secret_key = SECRET_KEY

FOOD_GROUPS = ["grain", "produce", "protein", "dairy", "other"]
STORAGE_TYPES = ["perishable", "shelf_safe"]


# ---------------------------------------------------------------------
# Database helpers

#open one connection per page and closes the db afterwares 
def get_db():
    if "db" not in g:
        g.db = psycopg2.connect(DATABASE_URL)
    return g.db


@app.teardown_appcontext
def close_db(_exc):
    db = g.pop("db", None)
    if db is not None:
        db.close()

# runs SELECT query + returns rows 
def query(sql, params=None, one=False):
    """Run a SELECT. Returns a list of dict rows (or one row / None)."""
    cur = get_db().cursor(cursor_factory=psycopg2.extras.RealDictCursor)
    try:
        cur.execute(sql, params)
        rows = cur.fetchall()
    finally:
        cur.close()
    if one:
        return rows[0] if rows else None
    return rows

#runs an INSERT, update or delete query and commits on success 
def execute(sql, params=None):
    """Run an INSERT / UPDATE / DELETE as one transaction.

    Commits on success and rolls back on any database error, then
    re-raises so the caller can show a message. Returns rows affected.
    """
    db = get_db()
    cur = db.cursor()
    try:
        cur.execute(sql, params)
        count = cur.rowcount
        db.commit()
        return count
    except psycopg2.Error:
        db.rollback()
        raise
    finally:
        cur.close()


def error_text(err):
    """First line of a database error, without the 'ERROR:' prefix."""
    lines = str(err).strip().splitlines()
    text = lines[0] if lines else "unknown error"
    return text.replace("ERROR:", "").strip()


def db_failed(err):
    """Show a friendly message for an unexpected database error."""
    flash(f"The database rejected that change: {error_text(err)}", "error")


def back_to(default_endpoint, **values):
    """Return to the page a form was submitted from (same-site paths only)."""
    target = request.form.get("back", "")
    if target.startswith("/") and not target.startswith("//"):
        return redirect(target)
    return redirect(url_for(default_endpoint, **values))


# ---------------------------------------------------------------------
# login check and a simple CSRF token so another
# website cannot submit forms on a logged-in student's behalf.
# ---------------------------------------------------------------------
def login_required(view):
    @wraps(view)
    def wrapped(*args, **kwargs):
        if "user_id" not in session:
            return redirect(url_for("login"))
        return view(*args, **kwargs)
    return wrapped


def csrf_token():
    if "_csrf" not in session:
        session["_csrf"] = secrets.token_hex(16)
    return session["_csrf"]


app.jinja_env.globals["csrf_token"] = csrf_token


@app.before_request
def check_csrf():
    if request.method == "POST":
        sent = request.form.get("_csrf", "")
        expected = session.get("_csrf", "")
        if not expected or not secrets.compare_digest(sent, expected):
            abort(400, "Form expired. Go back, reload the page, and try again.")


@app.template_filter("qty")
def qty_filter(value):
    """150.00 -> '150', 2.50 -> '2.5'."""
    if value is None:
        return ""
    text = f"{float(value):.2f}".rstrip("0").rstrip(".")
    return text or "0"


# ---------------------------------------------------------------------
# Input parsing - checking what user types and returing a value or error message 
# ---------------------------------------------------------------------
def parse_quantity(raw, allow_zero=False):
    """Return (Decimal, None) or (None, error message)."""
    try:
        q = Decimal((raw or "").strip()).quantize(Decimal("0.01"))
    except (InvalidOperation, ValueError):
        return None, "Enter the quantity as a number, like 2 or 150.5."
    if q < 0 or (q == 0 and not allow_zero):
        return None, "Quantity must be greater than zero."
    if q > Decimal("999999.99"):
        return None, "That quantity is too large."
    return q, None


def parse_date(raw):
    """Return (date or None, error message). An empty box means 'no date'."""
    raw = (raw or "").strip()
    if not raw:
        return None, None
    try:
        return date.fromisoformat(raw), None
    except ValueError:
        return None, "Enter the best-by date as YYYY-MM-DD."


# ---------------------------------------------------------------------
# Accounts: register, log in, log out
# ---------------------------------------------------------------------
@app.route("/")
def index():
    return redirect(url_for("inventory" if "user_id" in session else "login"))

# strpes a bcrpyt hash made by PostgreSQL but not pass word itself 
# NMAE USERNAME PHONE(optional)
@app.route("/register", methods=["GET", "POST"])
def register():
    form = {"name": "", "username": "", "phone": ""}
    if request.method == "POST":
        form = {
            "name": request.form.get("name", "").strip(),
            "username": request.form.get("username", "").strip(),
            "phone": request.form.get("phone", "").strip(),
        }
        password = request.form.get("password", "")
        confirm = request.form.get("confirm", "")

        error = None
        if not form["name"] or len(form["name"]) > 100:
            error = "Enter your name (up to 100 characters)."
        elif not re.fullmatch(r"[A-Za-z0-9_]{3,50}", form["username"]):
            error = "Username must be 3-50 letters, numbers, or underscores."
        elif len(form["phone"]) > 20:
            error = "Phone number is too long."
        elif len(password) < 8:
            error = "Password must be at least 8 characters."
        elif password != confirm:
            error = "The two passwords do not match."
        elif query("SELECT 1 FROM user_account WHERE username = %s",
                   (form["username"],), one=True):
            error = "That username is already taken."

        if error:
            flash(error, "error")
        else:
            try:
                # crypt() + gen_salt('bf') store a bcrypt hash, never the password.
                execute(
                    """INSERT INTO user_account (name, username, password_hash, phone_number)
                       VALUES (%s, %s, crypt(%s, gen_salt('bf')), %s)""",
                    (form["name"], form["username"], password, form["phone"] or None),
                )
            except psycopg2.Error as err:
                db_failed(err)
            else:
                flash("Account created. Log in below.", "ok")
                return redirect(url_for("login"))
    return render_template("register.html", form=form)

# LOGIN
# this will ask the db if the types password matches the hash or not 
# make sure to strip username and password to avoid invcluding whitespaces!! 
@app.route("/login", methods=["GET", "POST"])
def login():
    if request.method == "POST":
        username = request.form.get("username", "").strip()
        password = request.form.get("password", "")
        # The database compares the typed password with the stored hash.
        user = query(
            """SELECT user_id, name FROM user_account
               WHERE username = %s AND password_hash = crypt(%s, password_hash)""",
            (username, password), one=True)
        #from document 
        if user:
            session.clear()
            session["user_id"] = user["user_id"]
            session["name"] = user["name"]
            return redirect(url_for("inventory"))
        flash("Invalid username or password.", "error")
    return render_template("login.html", show_demo=SHOW_DEMO_HINT)

# ON CLICKING LOGOUT please return back to the inital login page
@app.route("/logout", methods=["POST"])
def logout():
    session.clear()
    return redirect(url_for("login"))


# ---------------------------------------------------------------------
# INVENTORY: including functions list, search, filter, sort, group, add, 
# # edit, delete.
# ---------------------------------------------------------------------

# ORDER BY text comes from these fixed dictionaries, never from user
# input so okay to put in SQL string 
SORTS = {
    "expiration": "i.expiration_date NULLS LAST, g.name",
    "name": "g.name",
    "food_group": "g.food_group, g.name",
    "quantity": "i.quantity DESC, g.name",
}
# g. = grocery_item 
GROUPS = {"food_group": "g.food_group", "storage_type": "g.storage_type"}


# routing to inbentory page once user LOGIN confirmed 
@app.route("/inventory")
@login_required
def inventory():
    uid = session["user_id"]
    f = {
        "q": request.args.get("q", "").strip(),
        "food_group": request.args.get("food_group", ""),
        "storage_type": request.args.get("storage_type", ""),
        "sort": request.args.get("sort", "expiration"),
        "group": request.args.get("group", ""),
    }
    if f["food_group"] not in FOOD_GROUPS:
        f["food_group"] = ""
    if f["storage_type"] not in STORAGE_TYPES:
        f["storage_type"] = ""
    if f["sort"] not in SORTS:
        f["sort"] = "expiration"
    if f["group"] not in GROUPS:
        f["group"] = ""

    order_by = SORTS[f["sort"]]
    if f["group"]:
        order_by = GROUPS[f["group"]] + ", " + order_by


    # page will build its filters as (%s = '' OR confition) so an empty box 
    # will skip filter
    # Escape LIKE wildcards so searching for "%" or "_" matches literally.
    escaped = f["q"].replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    items = query(
        f"""SELECT g.ingredient_id, g.name, g.food_group, g.storage_type,
                   i.quantity, i.unit,
                   (i.expiration_date - CURRENT_DATE)           AS days_left,
                   to_char(i.expiration_date, 'Mon DD, YYYY')   AS exp_label
            FROM user_inventory i
            JOIN grocery_item g ON g.ingredient_id = i.ingredient_id
            WHERE i.user_id = %s
              AND (%s = '' OR g.name ILIKE '%%' || %s || '%%')
              AND (%s = '' OR g.food_group = %s)
              AND (%s = '' OR g.storage_type = %s)
            ORDER BY {order_by}""",
        (uid, f["q"], escaped, f["food_group"], f["food_group"],
         f["storage_type"], f["storage_type"]))

    # Aggregates: how many items are expired / expiring within 3 days
    # (whole inventory, not just the filtered rows) ...
    alerts = query(
        """SELECT COUNT(*) FILTER (WHERE expiration_date < CURRENT_DATE)  AS expired,
                  COUNT(*) FILTER (WHERE expiration_date BETWEEN CURRENT_DATE
                                                              AND CURRENT_DATE + 3) AS soon
           FROM user_inventory WHERE user_id = %s""", (uid,), one=True)
    # ... and how many items the student has in each food group.
    group_counts = query(
        """SELECT g.food_group, COUNT(*) AS n
           FROM user_inventory i JOIN grocery_item g ON g.ingredient_id = i.ingredient_id
           WHERE i.user_id = %s GROUP BY g.food_group ORDER BY g.food_group""", (uid,))

    return render_template("inventory.html", items=items, f=f, alerts=alerts,
                           group_counts=group_counts, food_groups=FOOD_GROUPS,
                           storage_types=STORAGE_TYPES)
# WORKING 

def catalog():
    """Every ingredient a student can add, with its measuring unit."""
    return query("""SELECT ingredient_id, name, food_group, storage_type, base_unit
                    FROM grocery_item ORDER BY food_group, name""")

# ADDING INGREDIENTS TO ONES INVENTORY (PANTRY) 
# when adding, prompt user to choose from the catalog of ingredients, enter quanity,
# and expiration date (optional)
# if inventory already contains ingredient, increce quantity in pantry  
# + aleart user was already in pantry so quant was increased 
@app.route("/inventory/add", methods=["GET", "POST"])
@login_required
def inventory_add():
    uid = session["user_id"]
    form = {"ingredient_id": "", "quantity": "", "expiration_date": ""}
    if request.method == "POST":
        form = {k: request.form.get(k, "").strip() for k in form}
        quantity, q_err = parse_quantity(form["quantity"])
        exp, d_err = parse_date(form["expiration_date"])
        item = None
        if form["ingredient_id"].isdigit():
            item = query("SELECT ingredient_id, name, base_unit FROM grocery_item "
                         "WHERE ingredient_id = %s", (int(form["ingredient_id"]),), one=True)

        error = (None if item else "Choose an ingredient from the list.") or q_err or d_err
        if error:
            flash(error, "error")
        else:
            existing = query("SELECT 1 FROM user_inventory WHERE user_id = %s AND ingredient_id = %s",
                             (uid, item["ingredient_id"]), one=True)
            try:
                # The unit always comes from the ingredient (grams, ml, each),
                # so recipe matching never compares mismatched units.
                # An item already in the pantry gets its quantity increased.
                execute(
                    """INSERT INTO user_inventory (user_id, ingredient_id, quantity, unit, expiration_date)
                       VALUES (%s, %s, %s, %s, %s)
                       ON CONFLICT (user_id, ingredient_id) DO UPDATE
                       SET quantity = user_inventory.quantity + EXCLUDED.quantity,
                           expiration_date = COALESCE(EXCLUDED.expiration_date,
                                                      user_inventory.expiration_date)""",
                    (uid, item["ingredient_id"], quantity, item["base_unit"], exp))
            except psycopg2.Error as err:
                db_failed(err)
            else:
                # added ingredient already in pantrY y 
                if existing:
                    flash(f"{item['name']} was already in your pantry, so the quantity was increased.", "ok")
                else:
                    flash(f"Added {item['name']} to your pantry.", "ok")
                return redirect(url_for("inventory"))
    return render_template("inventory_form.html", mode="add", form=form,
                           ingredients=catalog(), row=None)

# looks up item in pantry and returns or throws 404 not found 
def get_row_or_404(uid, ingredient_id):
    row = query(
        """SELECT g.ingredient_id, g.name, g.food_group, i.quantity, i.unit,
                  to_char(i.expiration_date, 'YYYY-MM-DD') AS exp_iso
           FROM user_inventory i JOIN grocery_item g ON g.ingredient_id = i.ingredient_id
           WHERE i.user_id = %s AND i.ingredient_id = %s""", (uid, ingredient_id), one=True)
    if row is None:
        abort(404)
    return row

# EDITING AN IGNREDIENT   
@app.route("/inventory/<int:ingredient_id>/edit", methods=["GET", "POST"])
@login_required
def inventory_edit(ingredient_id):
    uid = session["user_id"]
    row = get_row_or_404(uid, ingredient_id)
    form = {"quantity": qty_filter(row["quantity"]), "expiration_date": row["exp_iso"] or ""}
    if request.method == "POST":
        form = {k: request.form.get(k, "").strip() for k in form}
        quantity, q_err = parse_quantity(form["quantity"], allow_zero=True)
        exp, d_err = parse_date(form["expiration_date"])
        if q_err or d_err:
            flash(q_err or d_err, "error")
        else:
            try:
                execute("""UPDATE user_inventory SET quantity = %s, expiration_date = %s
                           WHERE user_id = %s AND ingredient_id = %s""",
                        (quantity, exp, uid, ingredient_id))
            except psycopg2.Error as err:
                db_failed(err)
            else:
                flash(f"Updated {row['name']}.", "ok")
                return redirect(url_for("inventory"))
    return render_template("inventory_form.html", mode="edit", form=form,
                           row=row, ingredients=[])

# DELETING AN INGREDIENT FROM PANTRY 
@app.route("/inventory/<int:ingredient_id>/delete", methods=["POST"])
@login_required
def inventory_delete(ingredient_id):
    uid = session["user_id"]
    row = get_row_or_404(uid, ingredient_id)
    try:
        execute("DELETE FROM user_inventory WHERE user_id = %s AND ingredient_id = %s",
                (uid, ingredient_id))
    except psycopg2.Error as err:
        db_failed(err)
    else:
        flash(f"Removed {row['name']} from your pantry.", "ok")
    return redirect(url_for("inventory"))

# RECIPES 
# ---------------------------------------------------------------------
# Recipes: browse and match against the pantry,
# favorite, rate and review, and cook .
# ---------------------------------------------------------------------
MEAL_TYPES = ["breakfast", "lunch", "dinner", "snack"]

# Fixed ORDER BY choices. dropdown choices, sort by asc or desc 
RECIPE_SORTS = {
    "ready": "x.missing ASC, x.uses_expiring DESC, x.name",
    "expiring": "x.uses_expiring DESC, x.missing ASC, x.name",
    "rating": "x.avg_rating DESC NULLS LAST, x.review_count DESC, x.name",
    "calories": "x.calories ASC, x.name",
    "name": "x.name",
}


def get_recipe_or_404(recipe_id):
    recipe = query("SELECT recipe_id, name FROM recipe WHERE recipe_id = %s",
                   (recipe_id,), one=True)
    if recipe is None:
        abort(404)
    return recipe


@app.route("/recipes")
@login_required
def recipes():
    uid = session["user_id"]
    submitted = "f" in request.args       # false on the very first visit
    f = {
        "q": request.args.get("q", "").strip(),
        "meal_type": request.args.get("meal_type", ""),
        "max_calories": request.args.get("max_calories", "").strip(),
        "sort": request.args.get("sort", "ready"),
        # Hide recipes with the student's allergens unless they untick it.
        "hide_allergens": (request.args.get("hide_allergens") == "1") if submitted else True,
        "can_make": request.args.get("can_make") == "1",
        "favs_only": request.args.get("favs_only") == "1",
    }
    if f["meal_type"] not in MEAL_TYPES:
        f["meal_type"] = ""
    if f["sort"] not in RECIPE_SORTS:
        f["sort"] = "ready"
    max_cal = int(f["max_calories"]) if f["max_calories"].isdigit() and len(f["max_calories"]) < 6 else None
    if max_cal is None:
        f["max_calories"] = ""

    escaped = f["q"].replace("\\", "\\\\").replace("%", "\\%").replace("_", "\\_")
    rows = query(
        f"""SELECT * FROM (
                SELECT r.recipe_id, r.name, r.meal_type,
                       rc.calories_per_serving AS calories,
                       rc.protein_per_serving  AS protein,
                       rs.avg_rating, rs.review_count,
                       m.ingredients_needed    AS needed,
                       m.ingredients_missing   AS missing,
                       -- how many of the recipe's ingredients expire within 3 days
                       (SELECT COUNT(*) FROM recipe_ingredient ri
                          JOIN user_inventory ui ON ui.ingredient_id = ri.ingredient_id
                                                AND ui.user_id = %s
                         WHERE ri.recipe_id = r.recipe_id
                           AND ui.expiration_date BETWEEN CURRENT_DATE
                                                      AND CURRENT_DATE + 3) AS uses_expiring,
                       EXISTS (SELECT 1 FROM user_favorite fv
                                WHERE fv.user_id = %s AND fv.recipe_id = r.recipe_id) AS is_fav,
                       -- the student's allergens that this recipe contains
                       (SELECT string_agg(a.name, ', ' ORDER BY a.name)
                          FROM recipe_allergen ra
                          JOIN user_allergen ua ON ua.allergen_id = ra.allergen_id
                                               AND ua.user_id = %s
                          JOIN allergen a ON a.allergen_id = ra.allergen_id
                         WHERE ra.recipe_id = r.recipe_id) AS my_allergens
                FROM recipe r
                JOIN recipe_calories       rc ON rc.recipe_id = r.recipe_id
                JOIN recipe_rating_summary rs ON rs.recipe_id = r.recipe_id
                JOIN recipe_match(%s)      m  ON m.recipe_id  = r.recipe_id
            ) x
            WHERE (%s = '' OR x.name ILIKE '%%' || %s || '%%')
              AND (%s = '' OR x.meal_type = %s)
              AND (%s IS NULL OR x.calories <= %s)
              AND (NOT %s OR x.my_allergens IS NULL)
              AND (NOT %s OR x.missing = 0)
              AND (NOT %s OR x.is_fav)
            ORDER BY {RECIPE_SORTS[f['sort']]}""",
        (uid, uid, uid, uid, f["q"], escaped, f["meal_type"], f["meal_type"],
         max_cal, max_cal, f["hide_allergens"], f["can_make"], f["favs_only"]))

    my_allergens = [r["name"] for r in query(
        """SELECT a.name FROM user_allergen ua JOIN allergen a ON a.allergen_id = ua.allergen_id
           WHERE ua.user_id = %s ORDER BY a.name""", (uid,))]
    return render_template("recipes.html", recipes=rows, f=f, meal_types=MEAL_TYPES,
                           my_allergens=my_allergens)


@app.route("/recipes/<int:recipe_id>")
@login_required
def recipe_detail(recipe_id):
    uid = session["user_id"]
    recipe = query(
        """SELECT r.recipe_id, r.name, r.meal_type, r.serving_size, r.instructions,
                  rc.total_calories, rc.calories_per_serving, rc.protein_per_serving,
                  rc.carbs_per_serving, rc.fat_per_serving,
                  rs.avg_rating, rs.review_count
           FROM recipe r
           JOIN recipe_calories       rc ON rc.recipe_id = r.recipe_id
           JOIN recipe_rating_summary rs ON rs.recipe_id = r.recipe_id
           WHERE r.recipe_id = %s""", (recipe_id,), one=True)
    if recipe is None:
        abort(404)

    # Requirement 5: compare each ingredient with the student's pantry.
    ingredients = query(
        """SELECT g.name, ri.quantity AS needed, ri.unit,
                  i.quantity AS have,
                  (i.expiration_date - CURRENT_DATE) AS days_left,
                  CASE WHEN i.ingredient_id IS NULL THEN 'missing'
                       WHEN i.unit = ri.unit AND i.quantity >= ri.quantity THEN 'have'
                       ELSE 'short' END AS status
           FROM recipe_ingredient ri
           JOIN grocery_item g ON g.ingredient_id = ri.ingredient_id
           LEFT JOIN user_inventory i ON i.ingredient_id = ri.ingredient_id AND i.user_id = %s
           WHERE ri.recipe_id = %s
           ORDER BY g.name""", (uid, recipe_id))
    rank = {"missing": 0, "short": 1, "have": 2}
    ingredients.sort(key=lambda row: rank[row["status"]])      # problems first
    not_ready = sum(1 for row in ingredients if row["status"] != "have")

    allergens = query(
        """SELECT a.name, (ua.user_id IS NOT NULL) AS mine
           FROM recipe_allergen ra
           JOIN allergen a ON a.allergen_id = ra.allergen_id
           LEFT JOIN user_allergen ua ON ua.allergen_id = a.allergen_id AND ua.user_id = %s
           WHERE ra.recipe_id = %s
           ORDER BY (ua.user_id IS NOT NULL) DESC, a.name""", (uid, recipe_id))

    reviews = query(
        """SELECT u.username, x.rating, x.review_text,
                  to_char(x.rating_date, 'Mon DD, YYYY') AS date_label,
                  (x.user_id = %s) AS mine
           FROM user_recipe_rating x JOIN user_account u ON u.user_id = x.user_id
           WHERE x.recipe_id = %s
           ORDER BY (x.user_id = %s) DESC, x.rating_date DESC, u.username""",
        (uid, recipe_id, uid))
    mine = next((row for row in reviews if row["mine"]), None)

    is_fav = query("SELECT 1 FROM user_favorite WHERE user_id = %s AND recipe_id = %s",
                   (uid, recipe_id), one=True) is not None
    steps = [s.strip() for s in re.split(r"(?<=[.!?])\s+", recipe["instructions"]) if s.strip()]

    return render_template("recipe_detail.html", recipe=recipe, ingredients=ingredients,
                           not_ready=not_ready, allergens=allergens, reviews=reviews,
                           mine=mine, is_fav=is_fav, steps=steps)

# RECIPE FAVORITE: 
@app.route("/recipes/<int:recipe_id>/favorite", methods=["POST"])
@login_required
def recipe_favorite(recipe_id):
    uid = session["user_id"]
    get_recipe_or_404(recipe_id)
    try:
        # Delete the favorite if it exists; otherwise add it.
        if execute("DELETE FROM user_favorite WHERE user_id = %s AND recipe_id = %s",
                   (uid, recipe_id)) == 0:
            execute("""INSERT INTO user_favorite (user_id, recipe_id) VALUES (%s, %s)
                       ON CONFLICT DO NOTHING""", (uid, recipe_id))
    except psycopg2.Error as err:
        db_failed(err)
    return back_to("recipe_detail", recipe_id=recipe_id)


@app.route("/recipes/<int:recipe_id>/rate", methods=["POST"])
@login_required
def recipe_rate(recipe_id):
    uid = session["user_id"]
    recipe = get_recipe_or_404(recipe_id)
    rating = request.form.get("rating", "")
    review = request.form.get("review_text", "").strip()
    if rating not in ("1", "2", "3", "4", "5"):
        flash("Choose a rating from 1 to 5 stars.", "error")
    elif len(review) > 1000:
        flash("Keep reviews under 1,000 characters.", "error")
    else:
        try:
            # One rating per student per recipe: saving again replaces it.
            execute(
                """INSERT INTO user_recipe_rating (user_id, recipe_id, rating, review_text)
                   VALUES (%s, %s, %s, %s)
                   ON CONFLICT (user_id, recipe_id) DO UPDATE
                   SET rating = EXCLUDED.rating, review_text = EXCLUDED.review_text,
                       rating_date = CURRENT_DATE""",
                (uid, recipe_id, int(rating), review or None))
            flash(f"Saved your rating for {recipe['name']}.", "ok")
        except psycopg2.Error as err:
            db_failed(err)
    return redirect(url_for("recipe_detail", recipe_id=recipe_id))

# COOKING A RECIPE: decrement all the ingredients in the pantry during this transaction,
# if user has enough infredients, else: change nothing and alert user  
@app.route("/recipes/<int:recipe_id>/cook", methods=["POST"])
@login_required
def recipe_cook(recipe_id):
    uid = session["user_id"]
    recipe = get_recipe_or_404(recipe_id)
    try:
        # cook_recipe() (in setup.sql) subtracts every ingredient in ONE
        # transaction: if any ingredient is short, all changes are undone.
        execute("SELECT cook_recipe(%s, %s)", (uid, recipe_id))
    except psycopg2.Error as err:
        flash(f"Could not cook {recipe['name']}: {error_text(err)}. "
              "Nothing in your pantry was changed.", "error")
    else:
        flash(f"Cooked {recipe['name']}! The ingredients were taken out of your pantry.", "ok")
    return redirect(url_for("recipe_detail", recipe_id=recipe_id))

