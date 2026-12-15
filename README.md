# Projet Cloud : réseau social en microservices

Application de type réseau social (inscription, publications, likes, commentaires, abonnements, fil d'actualité, recherche de personnes), découpée en **quatre microservices Python Flask**, conteneurisés avec **Docker**, orchestrés en local avec **Docker Compose** et déployables sur **AWS** (ECR, ECS sur EC2, ALB, EFS) avec **Terraform**.

## Sommaire

1. [Vue d'ensemble](#1-vue-densemble)
2. [Architecture](#2-architecture)
3. [Structure du dépôt](#3-structure-du-dépôt)
4. [Configuration](#4-configuration)
5. [Les services](#5-les-services)
6. [Lancement en local sans Docker](#6-lancement-en-local-sans-docker)
7. [Lancement avec Docker Compose](#7-lancement-avec-docker-compose)
8. [Déploiement sur AWS avec Terraform](#8-déploiement-sur-aws-avec-terraform)
9. [Tests](#9-tests)
10. [Sécurité](#10-sécurité)
11. [Choix techniques et limites connues](#11-choix-techniques-et-limites-connues)
12. [Dépannage](#12-dépannage)
13. [Conventions d'équipe](#13-conventions-déquipe)
14. [État d'avancement](#14-état-davancement)

---

## 1. Vue d'ensemble

| Fonctionnalité | Service responsable |
|---|---|
| Créer un compte, se connecter, retrouver un utilisateur | **USER** |
| Publier un post (texte et/ou image), liker, commenter | **POST** |
| S'abonner, fil d'actualité, recherche de personnes | **FEED** |
| Pages web (HTML), session, appel des autres services | **UI** |

Technologies : Python 3.12, Flask, Jinja2, SQLite, PyJWT, Werkzeug, Requests, Docker, Docker Compose, Terraform, AWS.

---

## 2. Architecture

### 2.1 Vue d'ensemble

| Service | Port | Rôle | Stockage |
|---|---|---|---|
| **UI** | 5000 | Pages HTML (Flask + Jinja2), appelle les 3 autres services côté serveur | aucun (session dans un cookie signé) |
| **USER** | 5001 | Comptes, authentification, émission des tokens JWT | SQLite : `users` |
| **POST** | 5002 | Posts, likes, commentaires | SQLite : `posts`, `commentaires`, `likes` |
| **FEED** | 5003 | Abonnements, fil d'actualité, recherche | SQLite : `abonnements` |

```
Navigateur ──► UI ──┬──► USER  (users)
                    ├──► POST  (posts, commentaires, likes)
                    └──► FEED  (abonnements) ──┬──► POST
                                               └──► USER
```

### 2.2 Principes

- **Une base par service.** Aucun service n'ouvre la base d'un autre : les échanges passent uniquement par HTTP et JSON.
- **L'UI est un service comme les autres.** Elle ne contient aucune logique métier : elle appelle les API depuis le serveur (pas depuis le navigateur), ce qui évite les problèmes de CORS et garde le token hors du JavaScript.
- **Authentification sans état.** USER émet un token JWT signé, et chaque service le vérifie seul avec un secret partagé, sans rappeler USER.
- **Configuration par variables d'environnement.** Le même code tourne en local, dans Docker et sur ECS, seules les variables changent.
- **Pannes isolées.** Si un service est arrêté, les appels échouent proprement (voir 5.3 et 5.4) au lieu de provoquer des erreurs 500.

### 2.3 Exemple de parcours : afficher le fil d'actualité

```
1. Navigateur ── GET /feed ──────────────────────────────► UI
2. UI ── GET /feed  (Authorization: Bearer <token>) ─────► FEED
3. FEED : lit la table abonnements, construit la liste des auteurs (suivis + soi-même)
4. FEED ── GET /posts?authors=1,2,3&limit=50 ────────────► POST
            (même en-tête Authorization, retransmis)
5. POST : vérifie le token, lit la base, renvoie les posts triés du plus récent
6. FEED ── liste JSON ───────────────────────────────────► UI
7. UI : rend le template feed.html avec Jinja2 ──────────► Navigateur
```

### 2.4 Authentification

```
UI ── POST /login {pseudo, mdp} ──────────────► USER
                                                │ cherche le pseudo
                                                │ check_password_hash()
                                                │ jwt.encode(HS256, JWT_SECRET)
UI ◄── {token, user} ───────────────────────────┘
UI range token, user_id et pseudo dans la session Flask (cookie signé, 24 h)

UI ── Authorization: Bearer <token> ──────────► POST ou FEED
                                                │ jwt.decode(token, JWT_SECRET)
                                                └ g.user_id, g.pseudo
```

Contenu du token (`HS256`, durée 24 h) :

| Champ | Valeur |
|---|---|
| `sub` | identifiant de l'utilisateur, **sous forme de chaîne** (exigé par PyJWT récent) |
| `pseudo` | pseudo de l'utilisateur |
| `exp` | date d'expiration |

POST et FEED lisent l'identité de l'appelant **dans le token** et non dans le corps de la requête : un utilisateur ne peut donc pas publier ou s'abonner au nom d'un autre.

---

## 3. Structure du dépôt

```
projet/
├── README.md
├── docker-compose.yml
├── user/
│   ├── app.py
│   ├── requirements.txt          flask, pyjwt
│   ├── Dockerfile
│   └── .dockerignore
├── post/                         même structure (flask, pyjwt)
├── feed/                         même structure (flask, pyjwt, requests)
├── ui/
│   ├── app.py
│   ├── requirements.txt          flask, requests, tzdata
│   ├── Dockerfile
│   ├── .dockerignore
│   ├── templates/
│   │   ├── base.html             cadre commun : navigation, messages, pied de page
│   │   ├── _macros.html          carte_post, bouton_suivre
│   │   ├── index.html            accueil
│   │   ├── login.html            connexion
│   │   ├── register.html         inscription
│   │   ├── feed.html             fil + formulaire de publication
│   │   ├── post_detail.html      post + commentaires
│   │   ├── search.html           recherche et abonnement
│   │   ├── profile.html          mon profil
│   │   ├── user.html             profil d'un autre utilisateur
│   │   ├── 404.html
│   │   └── erreur.html           service indisponible
│   └── static/
│       ├── css/style.css         CSS simple (variables, responsive)
│       └── js/main.js
└── terraform/
    ├── versions.tf               providers et versions
    ├── variables.tf              paramètres
    ├── main.tf                   données, secrets générés, valeurs communes
    ├── network.tf                VPC, sous-réseaux, IGW, NAT, routes
    ├── security.tf               groupes de sécurité
    ├── ecr.tf                    dépôts d'images, groupes de logs
    ├── alb.tf                    ALB public et ALB interne
    ├── ecs.tf                    clusters, launch templates, ASG, capacity providers
    ├── efs.tf                    stockage des bases SQLite
    ├── services.tf               task definitions et services ECS
    └── outputs.tf                adresses utiles
```

---

## 4. Configuration

Toute la configuration passe par des variables d'environnement. Des valeurs par défaut existent pour le développement local : **ne jamais les utiliser en production**.

| Variable | Utilisée par | Valeur par défaut | Rôle |
|---|---|---|---|
| `JWT_SECRET` | USER, POST, FEED | `dev-secret-a-changer` | Signature et vérification des tokens. **Identique pour les trois.** |
| `DB_PATH` | USER, POST, FEED | `users.db` / `posts.db` / `feed.db` | Chemin du fichier SQLite |
| `USER_URL` | UI, FEED | `http://localhost:5001` | Adresse du service USER |
| `POST_URL` | UI, FEED | `http://localhost:5002` | Adresse du service POST |
| `FEED_URL` | UI | `http://localhost:5003` | Adresse du service FEED |
| `SECRET_KEY` | UI | `dev-secret-ui-a-changer` | Signature du cookie de session Flask |
| `FLASK_DEBUG` | UI | `1` (le Dockerfile met `0`) | Active le mode debug |

D'où viennent les valeurs selon l'environnement :

| Environnement | Source des variables |
|---|---|
| Local sans Docker | `export` dans le terminal, ou valeurs par défaut |
| Docker Compose | section `environment` de `docker-compose.yml` (et fichier `.env` facultatif) |
| AWS | task definitions ECS, générées par Terraform (secrets tirés par `random_password`) |

---

## 5. Les services

Tous les services répondent en JSON, et les erreurs ont la forme `{"erreur": "message"}`. Tous exposent `GET /health` (sans authentification), utilisé par les health checks de Docker Compose et des ALB.

### 5.1 USER (port 5001)

**Table `users`**

| Colonne | Type | Contrainte |
|---|---|---|
| `id` | INTEGER | clé primaire, auto-incrémentée |
| `nom`, `prenom` | TEXT | obligatoires |
| `pseudo` | TEXT | obligatoire, **UNIQUE** |
| `mdp_hash` | TEXT | hash salé du mot de passe (Werkzeug) |

**Routes**

| Méthode | Route | Corps / paramètres | Réponses |
|---|---|---|---|
| GET | `/health` | | 200 |
| POST | `/register` | JSON : `nom`, `prenom`, `pseudo`, `mdp` | 201 `{id, pseudo}`, 400 champ manquant, 409 pseudo déjà pris |
| POST | `/login` | JSON : `pseudo`, `mdp` | 200 `{token, user}`, 401 identifiants invalides |
| GET | `/users/<id>` | | 200 (infos publiques), 404 |
| GET | `/users/search?q=...` | | 200 liste de 20 résultats maximum |

Points techniques :
- Le mot de passe est haché avec `generate_password_hash` et vérifié avec `check_password_hash`. Le hash n'est **jamais** renvoyé (`user_public()` ne retourne que `id`, `pseudo`, `nom`, `prenom`).
- `/login` renvoie le **même message** si le pseudo n'existe pas ou si le mot de passe est faux, pour ne pas révéler quels pseudos existent.
- La recherche utilise `LIKE` avec les `%` placés dans la **valeur** du paramètre, ce qui garde la requête paramétrée.

### 5.2 POST (port 5002)

**Tables**

| Table | Colonnes |
|---|---|
| `posts` | `id`, `auteur_id`, `auteur_pseudo`, `texte`, `image_url`, `created_at` |
| `commentaires` | `id`, `post_id`, `user_id`, `pseudo`, `texte`, `created_at` |
| `likes` | `post_id`, `user_id`, **clé primaire composée** (`post_id`, `user_id`) |

Index : `posts(auteur_id)` et `commentaires(post_id)`.

**Routes** (toutes protégées par token, sauf `/health`)

| Méthode | Route | Description | Réponses |
|---|---|---|---|
| POST | `/posts` | Créer un post (`texte` et/ou `image_url`, 500 caractères max) | 201, 400, 401 |
| GET | `/posts` | Liste, du plus récent au plus ancien. `?authors=1,2,3` filtre par auteurs, `?limit=` (100 max, 50 par défaut) | 200, 400, 401 |
| GET | `/posts/<id>` | Un post | 200, 404 |
| POST | `/posts/<id>/like` | Liker (sans effet si déjà liké) | 200, 404 |
| DELETE | `/posts/<id>/like` | Retirer son like | 200, 404 |
| GET | `/posts/<id>/comments` | Commentaires, du plus ancien au plus récent | 200, 404 |
| POST | `/posts/<id>/comments` | Commenter (`texte`, 300 caractères max) | 201, 400, 404 |

Format d'un post renvoyé :

```json
{
  "id": 12,
  "auteur_id": 3,
  "auteur_pseudo": "marie",
  "texte": "Mon premier post",
  "image_url": null,
  "created_at": "2026-11-25T09:00:00.123456+00:00",
  "nb_likes": 2,
  "nb_commentaires": 1,
  "like_par_moi": true
}
```

Points techniques :
- **Pas de double like** : la clé primaire composée l'interdit au niveau de la base, et `INSERT OR IGNORE` rend l'opération sans effet.
- **`nb_likes`, `nb_commentaires` et `like_par_moi`** sont calculés par des sous-requêtes SQL (`COUNT(*)`, `EXISTS`). Les services appelants n'ont rien à recompter.
- **`auteur_pseudo` est copié dans le post** à partir du token : afficher un fil ne nécessite aucun appel à USER (dénormalisation volontaire, possible car le pseudo n'est pas modifiable).
- **Décorateur `@token_required`** : lit l'en-tête `Authorization: Bearer`, décode le token et remplit `g.user_id` et `g.pseudo`. Il renvoie 401 si le token est absent, expiré ou invalide.
- Le filtre `authors` construit uniquement des `?` pour la clause `IN (...)` : la requête reste paramétrée.

### 5.3 FEED (port 5003)

**Table `abonnements`**

| Colonne | Contrainte |
|---|---|
| `suiveur_id` | clé primaire composée avec `suivi_id` |
| `suivi_id` | |
| | `CHECK (suiveur_id != suivi_id)` : pas d'abonnement à soi-même |

Index sur `suivi_id`.

**Routes** (toutes protégées par token, sauf `/health`)

| Méthode | Route | Description | Réponses |
|---|---|---|---|
| POST | `/follow/<id>` | S'abonner (vérifie l'existence auprès de USER) | 200, 400 (soi-même), 404, 502, 503 |
| DELETE | `/follow/<id>` | Se désabonner | 200 |
| GET | `/following` | Ids des personnes suivies : `{ids, total}` | 200 |
| GET | `/followers` | Ids des abonnés : `{ids, total}` | 200 |
| GET | `/feed` | Fil d'actualité (`?limit=`, 100 max) | 200, 400, 502, 503 |
| GET | `/search?q=...` | Recherche d'utilisateurs avec `suivi_par_moi` | 200, 502, 503 |

Points techniques :
- **Le fil** : FEED lit les abonnements dans sa base, ajoute l'utilisateur lui-même, puis appelle `GET /posts?authors=...` sur POST en **retransmettant l'en-tête `Authorization`**. Sans cette retransmission, POST répondrait 401.
- **La recherche** : FEED appelle `GET /users/search` sur USER, retire l'utilisateur courant des résultats et ajoute `suivi_par_moi` à chaque résultat.
- **Appels sortants** : toujours avec un `timeout` de 5 secondes, pour qu'un service lent ne bloque pas FEED.
- **Codes d'erreur** : **503** quand le service appelé est injoignable (`requests.RequestException`), **502** quand il répond mais avec une erreur. Cette distinction aide à localiser la panne.

### 5.4 UI (port 5000)

Application Flask avec templates Jinja2. Elle conserve dans la **session** (cookie signé par `SECRET_KEY`, durée 24 h) : `token`, `user_id` et `pseudo`.

**Routes**

| Méthode | Route | Connexion requise | Services appelés |
|---|---|---|---|
| GET | `/` | non (redirige vers `/feed` si connecté) | aucun |
| GET, POST | `/register` | non | USER |
| GET, POST | `/login` | non | USER |
| POST | `/logout` | non | aucun |
| GET | `/feed` | oui | FEED |
| POST | `/posts/new` | oui | POST |
| GET | `/post/<id>` | oui | POST |
| POST | `/post/<id>/like` | oui | POST |
| POST | `/post/<id>/comment` | oui | POST |
| GET | `/search` | oui | FEED |
| POST | `/follow/<id>` | oui | FEED |
| GET | `/profile` | oui | USER, FEED, POST |
| GET | `/user/<id>` | oui | USER, FEED, POST |
| GET | `/health` | non | aucun |

Points techniques :
- **Fonction `appel()`** : point d'entrée unique vers les autres services (méthode, adresse, JSON, token, timeout). Elle transforme les pannes en exceptions que l'UI sait afficher.
- **Gestion des erreurs** : service injoignable ou erreur 5xx → page « Oups » (code 503) qui **nomme le service en cause** ; token expiré (401) → retour à la connexion avec un message ; page inconnue → 404 personnalisée. Chaque erreur est aussi écrite dans les logs.
- **Validation** : mot de passe de 8 caractères minimum et confirmation (côté serveur **et** côté navigateur), longueurs maximales des posts et commentaires alignées sur celles de POST, adresse d'image limitée à `http://` et `https://`.
- **Redirections sûres** : le paramètre `next` n'accepte que des chemins internes (protection contre les redirections ouvertes).
- **Échappement** : Jinja2 échappe tout le contenu utilisateur (protection contre le XSS).
- **Affichage des dates** : filtre `datefr` (fuseau Europe/Paris, format `jj/mm/aaaa à hh:mm`).
- **Front** : CSS simple sans SCSS (variables CSS, Flexbox, media queries), JavaScript limité à l'interface : menu mobile, afficher/masquer le mot de passe, vérification de la confirmation, compteur de caractères, disparition automatique des messages de succès.

---

## 6. Lancement en local sans Docker

Un terminal par service, dans chacun des dossiers `user`, `post`, `feed`, `ui` :

```bash
cd user
python3 -m venv venv                  # une seule fois
source venv/bin/activate              # Windows : venv\Scripts\activate
python -m pip install -r requirements.txt   # une seule fois
export JWT_SECRET=mon-secret          # USER, POST, FEED : même valeur
python app.py
```

Utiliser `python -m pip` (et non `pip` seul) garantit que le paquet est installé dans l'environnement qu'on lance.

Vérification (les 4 doivent répondre `{"status":"ok"}`) :

```bash
curl http://localhost:5001/health
curl http://localhost:5002/health
curl http://localhost:5003/health
curl http://localhost:5000/health
```

Puis ouvrir `http://localhost:5000`.

---

## 7. Lancement avec Docker Compose

```bash
docker compose up --build
```

Application sur `http://localhost:5000` (Docker Desktop doit être démarré).

Ce que fait `docker-compose.yml` :
- construit les 4 images depuis les dossiers `user/`, `post/`, `feed/`, `ui/` ;
- crée **trois volumes** (`user-data`, `post-data`, `feed-data`), montés sur `/data`, avec `DB_PATH` qui pointe dedans : une base SQLite par service, conservée entre deux lancements ;
- remplace `localhost` par les **noms de services** (`http://user:5001`, `http://post:5002`, `http://feed:5003`) ;
- déclare des **health checks** sur `/health` et un ordre de démarrage : USER et POST, puis FEED, puis UI ;
- lit `JWT_SECRET` et `SECRET_KEY` depuis l'environnement ou un fichier `.env` facultatif, avec une valeur par défaut de développement.

Commandes utiles :

```bash
docker compose ps                 # état et santé des conteneurs
docker compose logs -f feed       # logs d'un service
docker compose down               # arrête, conserve les données
docker compose down -v            # arrête ET supprime les volumes (bases effacées)
```

Les **Dockerfiles** suivent le même modèle (image `python:3.12-slim`) : `requirements.txt` est copié et installé **avant** le reste du code, pour que Docker réutilise le cache des dépendances quand seul le code change.

Chaque dossier contient un **`.dockerignore`** qui exclut `venv`, `__pycache__`, `*.pyc`, `*.db` et `.env` du contexte de build : un venv créé sous WSL contient des liens symboliques que Windows ne sait pas lire, et les bases locales n'ont rien à faire dans une image.

---

## 8. Déploiement sur AWS avec Terraform

Le dossier `terraform/` décrit toute l'infrastructure pour un compte **AWS Academy (Learner Lab)** : les rôles IAM existants `LabRole` et `LabInstanceProfile` sont réutilisés (la création de rôles est interdite dans ce type de compte).

### 8.1 Architecture cible

```
                         Internet
                             │ HTTP :80
                    ┌────────▼────────┐
                    │   ALB public    │   sous-réseaux publics
                    └────────┬────────┘
   ┌─────────────────────────▼──────────────────────────┐
   │ Cluster ECS « ui » : conteneur UI                   │
   └─────────────────────────┬──────────────────────────┘
                             │ HTTP :5001 / :5002 / :5003
                    ┌────────▼────────┐
                    │   ALB interne   │   sous-réseaux privés
                    └──┬──────┬─────┬─┘
   ┌───────────────────▼──────▼─────▼───────────────────┐
   │ Cluster ECS « ms » : USER │ POST │ FEED             │
   └──────────┬──────────┬──────────┬───────────────────┘
              ▼          ▼          ▼
            EFS : /user   /post    /feed     (une base SQLite par service)
```

### 8.2 Ressources créées (73)

Le `terraform plan` annonce **73 ressources** (issues de 44 blocs : `for_each` et `count` en créent plusieurs d'un coup).

| Domaine | Ressources |
|---|---|
| Réseau | 1 VPC `10.0.0.0/16`, 2 sous-réseaux publics et 2 privés (2 zones de disponibilité), 1 Internet Gateway, 1 NAT Gateway, 2 tables de routage |
| Sécurité | 5 groupes de sécurité (ALB public, UI, ALB interne, microservices, EFS) et leurs règles |
| Images | 4 dépôts ECR (`<projet>-ui`, `-user`, `-post`, `-feed`), analyse des vulnérabilités à l'envoi |
| Équilibrage | ALB public (port 80 vers l'UI), ALB interne (ports 5001, 5002, 5003 vers USER, POST, FEED), 4 target groups |
| Calcul | 2 clusters ECS (`<projet>-ui`, `<projet>-ms`), chacun avec 1 launch template, 1 Auto Scaling Group (1 à 2 machines `t3.small`) et 1 capacity provider |
| Conteneurs | 4 task definitions et 4 services ECS |
| Données | 1 système de fichiers EFS chiffré, 2 mount targets, 3 points d'accès (`/user`, `/post`, `/feed`) |
| Observabilité | 4 groupes de logs CloudWatch (rétention 7 jours) |
| Secrets | `JWT_SECRET` et `SECRET_KEY` générés par `random_password` |

### 8.3 Réseau et sécurité

Chemin autorisé, et **seulement celui-ci** : internet → ALB public → UI → ALB interne → microservices → EFS.

| Règle d'entrée | Depuis |
|---|---|
| ALB public : TCP 80 | internet (`0.0.0.0/0`) |
| UI : TCP 32768-65535 | ALB public |
| ALB interne : TCP 5001-5003 | UI et microservices (FEED appelle USER et POST à travers l'ALB interne) |
| Microservices : TCP 32768-65535 | ALB interne |
| EFS : TCP 2049 (NFS) | microservices |

Les machines des clusters sont dans des sous-réseaux **privés** : elles n'ont pas d'adresse publique et sortent vers internet (ECR, ECS, CloudWatch) par la NAT Gateway. Les règles sont des ressources distinctes (`aws_vpc_security_group_ingress_rule`) car certains groupes se référencent mutuellement.

### 8.4 Choix de conception

- **ALB interne avec un port par service.** Le listener 5001 va vers USER, 5002 vers POST, 5003 vers FEED. `USER_URL`, `POST_URL` et `FEED_URL` pointent vers le même ALB avec le bon port : **le code des services n'a pas à changer**.
- **Réseau `bridge` avec ports dynamiques** (`hostPort = 0`). Le mode `awsvpc` donne une carte réseau à chaque conteneur, et une machine `t3.small` n'en supporte que 3, ce qui limiterait le nombre de conteneurs. En `bridge`, Docker attribue un port libre et l'ALB le retrouve via ECS.
- **SQLite sur EFS.** Chaque service a son propre dossier via un point d'accès, monté sur `/data`, ce qui conserve le code actuel (`DB_PATH`) et évite le coût de trois bases RDS. Conséquence : **un seul conteneur par microservice** (`desired_count = 1`) et, à chaque mise à jour, `deployment_minimum_healthy_percent = 0` : l'ancien conteneur s'arrête avant le nouveau, pour que deux conteneurs n'écrivent jamais dans le même fichier. L'UI, sans état, se met à jour sans coupure (100 % minimum, 200 % maximum).
- **Deux clusters ECS** comme dans l'architecture demandée : un pour l'UI, un pour les microservices, chacun avec son propre Auto Scaling Group.
- **Secrets générés** (`random_password`) : rien à saisir ni à écrire dans le code.
- **Ressources limitées** : 128 unités de CPU et 256 Mo par conteneur.

### 8.5 Déploiement pas à pas

Depuis la racine du projet, dans un terminal WSL.

1. **Identifiants du Learner Lab** : dans *AWS Details*, puis *AWS CLI*, copier la clé, le secret et le **session token** dans `~/.aws/credentials`. Ils expirent à la fin de la session. Vérification : `aws sts get-caller-identity`.
2. **Initialisation** :
   ```bash
   terraform -chdir=terraform init
   terraform -chdir=terraform plan        # aperçu, sans rien créer
   ```
3. **Créer d'abord les dépôts d'images** :
   ```bash
   terraform -chdir=terraform apply -target=aws_ecr_repository.repo
   ```
4. **Construire et pousser les 4 images** :
   ```bash
   REGISTRY=$(terraform -chdir=terraform output -raw ecr_registry)
   aws ecr get-login-password --region us-east-1 | docker login --username AWS --password-stdin $REGISTRY
   for s in ui user post feed; do
     docker build -t $REGISTRY/fil-actualite-$s:latest ./$s
     docker push $REGISTRY/fil-actualite-$s:latest
   done
   ```
5. **Créer le reste** :
   ```bash
   terraform -chdir=terraform apply
   ```
6. **Ouvrir l'application** après 3 à 5 minutes (démarrage des machines puis des conteneurs) :
   ```bash
   terraform -chdir=terraform output app_url
   ```
7. **Forcer un redémarrage** si un service reste bloqué :
   ```bash
   aws ecs update-service --cluster fil-actualite-ms --service user --force-new-deployment
   ```

**Variables Terraform** (fichier `terraform.tfvars`, facultatif) :

| Variable | Défaut | Rôle |
|---|---|---|
| `region` | `us-east-1` | Région AWS |
| `project_name` | `fil-actualite` | Préfixe des noms (22 caractères max) |
| `instance_type` | `t3.small` | Type des machines EC2 |
| `image_tag` | `latest` | Tag des images ECR |
| `ui_desired_count` | `1` | Nombre de conteneurs UI |
| `log_retention_days` | `7` | Conservation des logs |
| `lab_role_name` | `LabRole` | Rôle IAM existant |
| `lab_instance_profile_name` | `LabInstanceProfile` | Instance profile existant |

**Sorties** : `app_url`, `internal_alb_dns`, `ecr_repositories`, `ecr_registry`.

### 8.6 Coûts et nettoyage

La NAT Gateway, les deux ALB et les deux machines `t3.small` consomment des crédits **en continu**, même sans trafic. Supprimer tout après chaque séance de travail :

```bash
terraform -chdir=terraform destroy
```

Si une ressource résiste (machines encore enregistrées dans un cluster), relancer la commande une seconde fois.

`terraform.tfstate` contient les secrets générés : il est exclu par `terraform/.gitignore` et **ne doit jamais être commité**. Le fichier `.terraform.lock.hcl` (versions des providers) doit en revanche l'être.

---

## 9. Tests

### 9.1 Test manuel dans le navigateur

1. Créer un compte, se connecter : le fil est vide.
2. Publier un post, le liker et le « déliker », ajouter un commentaire.
3. Dans une fenêtre de navigation privée, créer un second compte et publier un post.
4. Avec le premier compte : rechercher le second pseudo, s'abonner, vérifier que son post apparaît dans le fil, puis se désabonner.
5. Ouvrir les profils, puis se déconnecter : `/feed` doit renvoyer vers la connexion.

### 9.2 Test des API avec curl

Les exemples utilisent des fichiers JSON pour éviter les problèmes de guillemets sous PowerShell (`login.json` contient `{"pseudo":"marie","mdp":"secret123"}`) :

```powershell
curl.exe -X POST http://localhost:5001/register -H "Content-Type: application/json" -d "@marie.json"
$TOKEN = (curl.exe -s -X POST http://localhost:5001/login -H "Content-Type: application/json" -d "@login.json" | ConvertFrom-Json).token
curl.exe -X POST http://localhost:5002/posts -H "Content-Type: application/json" -H "Authorization: Bearer $TOKEN" -d "@post1.json"
curl.exe http://localhost:5003/feed -H "Authorization: Bearer $TOKEN"
```

Sous bash (WSL), la syntaxe `-d '{"pseudo":"marie","mdp":"secret123"}'` fonctionne directement. L'option `-i` de curl affiche le code HTTP.

### 9.3 Cas d'erreur à vérifier

| Cas | Résultat attendu |
|---|---|
| `/register` avec un pseudo existant | 409 |
| `/login` avec un mauvais mot de passe | 401 |
| Appel de POST ou FEED sans token | 401 |
| Token avec un autre `JWT_SECRET` | 401 |
| `/follow/<son propre id>` | 400 |
| `/follow/99` (utilisateur inexistant) | 404 |
| FEED appelé alors que POST est arrêté | 503 (« Service POST indisponible ») |
| Ouvrir `/feed` dans l'UI alors qu'un service est arrêté | page « Oups » qui nomme le service |

---

## 10. Sécurité

**Mesures en place**

| Mesure | Détail |
|---|---|
| Mots de passe hachés | hash salé (Werkzeug), jamais stockés ni renvoyés en clair |
| Requêtes SQL paramétrées | aucune valeur utilisateur n'est insérée dans une requête : pas d'injection SQL |
| Message de connexion unique | le pseudo inconnu et le mauvais mot de passe donnent la même réponse |
| Tokens JWT | signés (HS256) et à durée limitée (24 h) |
| Identité tirée du token | l'auteur d'un post ou d'un abonnement ne peut pas être falsifié |
| Échappement du HTML | Jinja2 protège contre le XSS |
| Redirections contrôlées | `next` n'accepte que des chemins internes |
| Adresses d'image filtrées | `http://` et `https://` uniquement |
| Cookie de session | signé, `HttpOnly`, `SameSite=Lax` |
| Réseau AWS | microservices sans adresse publique, groupes de sécurité qui n'ouvrent que le chemin nécessaire |
| Secrets | générés par Terraform, absents du code |

**Limites connues** (acceptables pour un projet de cours, à signaler)

- **Pas de protection CSRF** sur les formulaires de l'UI.
- **HTTP uniquement** sur AWS : le HTTPS demanderait un nom de domaine et un certificat.
- **Cookie de session signé mais lisible** : il contient le token JWT. La signature empêche la modification, pas la lecture.
- **Secret JWT symétrique et partagé** : tout service qui le possède peut aussi émettre des tokens. Une clé asymétrique (RS256) corrigerait cela.
- **Pas de limitation du nombre de tentatives** de connexion.
- **Secrets dans la task definition et dans l'état Terraform** : un gestionnaire de secrets (AWS Secrets Manager) serait plus adapté en production.
- **Règles de mot de passe** appliquées par l'UI seulement, pas par USER.
- **`debug=True`** : s'il reste écrit en dur dans `app.run(...)`, il doit être piloté par la variable `FLASK_DEBUG` avant tout déploiement.

---

## 11. Choix techniques et limites connues

| Sujet | Choix | Conséquence |
|---|---|---|
| Base de données | SQLite, un fichier par service | Simple, mais **un seul écrivain** par base : pas de réplication d'un microservice |
| Stockage persistant | EFS | Les données survivent au remplacement d'une machine. Les verrous de fichiers sur NFS sont plus lents que sur un disque local |
| Fil d'actualité | calculé à la lecture (FEED interroge POST à chaque affichage) | Simple et toujours à jour, mais plus coûteux si le nombre d'abonnements augmente |
| `auteur_pseudo` dans les posts | copie (dénormalisation) | Évite des appels à USER, mais impose un pseudo non modifiable |
| Images | simple adresse (`image_url`) | Pas de téléversement de fichier. Cela demanderait un stockage partagé (par exemple S3) |
| Pagination | `limit` seulement | Pas de pagination par page ou curseur |
| Mises à jour en direct | aucune | Il faut recharger la page pour voir les nouveaux posts |
| Auto-like | autorisé, sauf règle ajoutée à POST | Possible à interdire côté POST (400) puis à masquer dans l'UI |

Pistes d'évolution : bases RDS pour permettre plusieurs conteneurs par service, HTTPS avec un certificat ACM, `gunicorn` à la place du serveur de développement Flask, modification du profil (`PUT /users/me`), téléversement d'images, pagination, pipeline de déploiement automatique.

---

## 12. Dépannage

| Symptôme | Cause probable | Solution |
|---|---|---|
| `ModuleNotFoundError: No module named 'jwt'` | `pip` installe hors du venv, ou paquet `jwt` au lieu de `pyjwt` | `python -m pip install -r requirements.txt` |
| `Address already in use` | un ancien processus ou conteneur occupe le port | l'arrêter, ou `docker compose down` |
| 401 « Token invalide » sur POST ou FEED | `JWT_SECRET` différent de celui de USER | même valeur pour les trois services |
| `table ... has no column named ...` | ancienne base créée avec un autre schéma (`CREATE TABLE IF NOT EXISTS` ne modifie pas une table existante) | supprimer le fichier `.db` du service et le relancer |
| Page « Oups » dans l'UI | un service est arrêté ou en erreur | lire le message (il nomme le service), puis les logs de ce service |
| `IndexError: No item with that key` | un nom de colonne ou de clé ne correspond pas à la requête SQL | comparer les noms avec la requête |
| `curl` échoue sous PowerShell | `curl` est un alias de `Invoke-WebRequest` | utiliser `curl.exe`, avec un fichier `-d "@fichier.json"` |
| Docker : `failed to connect to the docker API` | Docker Desktop n'est pas démarré | le lancer et attendre « Engine running » |
| Docker : `The file cannot be accessed by the system` pendant le build | le dossier `venv/` (créé sous WSL) est envoyé dans le contexte de build | ajouter un `.dockerignore` excluant `venv` |
| `invalid interpolation format` dans le compose | syntaxe `${VAR:-valeur}` mal recopiée (tiret manquant) | écrire `:-` |
| Comptes disparus avec Docker Compose | les volumes Docker sont neufs, distincts des `.db` locaux | recréer les comptes, ou copier les bases avec `docker compose cp` |
| `ExpiredToken` avec Terraform ou la CLI AWS | session du Learner Lab expirée | recopier les identifiants de *AWS Details* |
| Tâche ECS qui ne démarre pas | image absente d'ECR, ou machine pas encore enregistrée | pousser les images, attendre, puis `update-service --force-new-deployment` |

---

## 13. Conventions d'équipe

- Les champs JSON sont en français et **identiques** dans tous les services (`pseudo`, `mdp`, `nom`, `prenom`, `texte`, `auteur_pseudo`, `created_at`, etc.).
- Les erreurs sont renvoyées en JSON : `{"erreur": "message"}`.
- Les dates sont au format ISO 8601, en UTC.
- Toute modification d'un endpoint ou d'un format de réponse est annoncée à l'équipe : l'UI et FEED en dépendent.
- Ne jamais commiter : `venv/`, `*.db`, `.env`, `terraform.tfstate`, `*.tfvars`.

---

## 14. État d'avancement

- [x] Service USER
- [x] Service POST
- [x] Service FEED
- [x] Service UI
- [x] `docker-compose.yml`
- [x] Dockerfiles et `.dockerignore`
- [x] Terraform écrit (réseau, ALB, ECS, EFS, ECR)
- [ ] Test complet avec Docker Compose
- [ ] Déploiement sur AWS validé (`terraform apply`)