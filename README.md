# Board game rental: game administration

## Requirements

- JDK 21
- Maven 3.9+
- PostgreSQL 15+ running locally, or access to apex2.taltech.ee over SSH

## Configure

Settings are read from environment variables or from a `.env` file next to `pom.xml`. Create it from the template:

```powershell
Copy-Item .env.example .env
```

For a local PostgreSQL nothing has to be set: the application connects as `postgres`/`postgres` to the
database `board_game` and creates it if it does not exist.

For apex2.taltech.ee, set in `.env`:

```properties
SSH_ENABLED=true
SSH_USERNAME=<your uni-id>
SSH_PASSWORD=<password>
DB_URL=jdbc:postgresql://localhost:5433/<your uni-id>
DB_USERNAME=<your uni-id>
DB_PASSWORD=<password>
APP_DB_USERNAME=<your uni-id>_admin_user
APP_DB_PASSWORD=<password for the application user>
```

## Run

```powershell
mvn spring-boot:run
```

On the first start the application creates the tables, classifiers and sample data.

Open http://localhost:8080/login and sign in as the sample administrator `mari.tamm@lauamang.ee`,
password `Parool123`.

If port 8080 is taken, start on another port:

```powershell
mvn spring-boot:run "-Dspring-boot.run.arguments=--server.port=8081"
```

## Run with Docker

Requires Docker with Compose. JDK, Maven and PostgreSQL are not needed: Compose builds the application and
starts PostgreSQL in a container.

```powershell
docker compose up --build
```

Open http://localhost:8080/login and sign in as `mari.tamm@lauamang.ee`, password `Parool123`.
The application connects as the least-privileged user `board_game_admin_user`. Test persons from
apex2 (`testandmed`) are not loaded.

If port 8080 is taken:

```powershell
$env:APP_PORT=8090; docker compose up --build
```

Stop with `docker compose down`. The data stays in the volume `db-data`; `docker compose down -v`
deletes it, and the next start creates the database again.
