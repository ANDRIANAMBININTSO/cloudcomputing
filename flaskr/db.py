import sqlite3

import click
from flask import current_app, g


def get_db():
    # si aucune connexion n'existe encore pour cette requête on en crée une
    if 'db' not in g:
        g.db = sqlite3.connect(
            current_app.config['DATABASE'],
            detect_types=sqlite3.PARSE_DECLTYPES
        )
        # les lignes retournées se comportent en dictionnaires
        g.db.row_factory = sqlite3.Row
    
    return g.db

def close_db(e=None):
    db = g.pop('db', None)
    # si le connexion existe, on ferme
    if db is not None:
        db.close()

def init_db():
    db = get_db()
    # executer les commandes du fichier sql
    with current_app.open_resource('schema.sql') as f:
        db.executescript(f.read().decode('utf8'))

# sert a creer une commande dans le terminal --> flask --app flaskr init-db
@click.command('init-db')
def init_db_command():
    init_db()
    click.echo('Initialized the database')

# Flask ne connait pas les fonctions définies ici, il faut les lui donner
# cette fonction sera appelé dans __init__.py pour regler le probleme
def init_app(app):
    # quand une requete a été traité et la reponse envoyée, on ferme
    app.teardown_appcontext(close_db)
    # ajoute init-db a la liste des commandes disponibles avec flask, pour que flask --app flaskr init-db fonctionne
    app.cli.add_command(init_db_command)