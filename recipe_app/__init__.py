"""MiniWorld: Recipe & Grocery Manager.

main.py calls create_app() to get the Flask app. All routes and SQL live
in recipe_app/app.py.
"""
from .app import app


def create_app():
    return app
