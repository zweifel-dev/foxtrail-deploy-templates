# Database setup

Foxtrail needs one PostgreSQL 16 database, `foxtrail`, that accepts TLS. `database/create.sql` creates it with two roles:

- `foxtrail` owns the database. At each start Foxtrail migrates its schemas (`delivery`, `metrics`, `people`, `product`, `review`, `usage`, `freshness`, `graph`, `activity`) and the tables in `public`. It needs no extension.
- `foxtrail_devlake` owns the schema `devlake`, where Foxtrail's delivery collector keeps its tables. `foxtrail` is a member, so it can read them.

## Create it

Run the script once, as your admin user, against the `postgres` database:

```sh
psql "host=<your-db-host> dbname=postgres user=<admin> sslmode=require" \
  -v foxtrail_password='<password for foxtrail>' \
  -v devlake_password='<password for foxtrail_devlake>' \
  -f database/create.sql
```

Generate the passwords with `openssl rand -hex 24`; hex needs no URL encoding. Running the script again changes only the passwords.

The script makes your admin user a member of both roles, which PostgreSQL 16 requires unless it's a superuser. You may revoke that afterwards: `REVOKE foxtrail, foxtrail_devlake FROM <admin>;`. The script also shows, commented out, how to stop other roles connecting to `foxtrail`.

## Connection URLs

```text
FOXTRAIL_DATABASE_URL  postgresql://foxtrail:<password>@<host>:5432/foxtrail?sslmode=require
DB_URL                 postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake
```

`FOXTRAIL_DATABASE_URL` is Foxtrail's; `DB_URL` is the delivery collector's.

URL-encode a password that isn't hex. Foxtrail asks for TLS from any host other than `localhost`, `127.0.0.1` or `postgres`.
