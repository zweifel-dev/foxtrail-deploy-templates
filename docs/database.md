# Database setup

Foxtrail needs one PostgreSQL 16 database, `foxtrail`, with two roles:

- `foxtrail` owns the database. Foxtrail's migration step creates its own schemas (`delivery`, `metrics`, `people`, `product`, `review`, `usage`, `freshness`, `graph`, `activity`) and the tables in `public` at each start, and needs no extension.
- `foxtrail_devlake` owns the schema `devlake` in the same database. DevLake creates and migrates its own tables there.
- `foxtrail` is a member of `foxtrail_devlake`, so Foxtrail's delivery sync can read DevLake's tables.

`database/create.sql` creates all of it. Run it once, as your administrator (on RDS, the master user), against the `postgres` database. The two passwords are `psql` variables, so they are never written in a file:

```sh
psql "host=<your-db-host> dbname=postgres user=<admin> sslmode=require" \
  -v foxtrail_password='<password for foxtrail>' \
  -v devlake_password='<password for foxtrail_devlake>' \
  -f database/create.sql
```

Generate the passwords with `openssl rand -hex 24`: hex passwords need no URL encoding in the connection URLs below. Running the script again changes nothing except the two passwords.

On PostgreSQL 16 a user that is not a superuser, such as the RDS master user, may create a database or schema owned by another role only when it is a member of that role. The script therefore makes the user that runs it a member of `foxtrail` and `foxtrail_devlake`. You may revoke that afterwards (`REVOKE foxtrail, foxtrail_devlake FROM <admin>;`). The script also shows, commented out, how to stop every other role from connecting to `foxtrail`.

The connection URLs, which go into the secrets:

```text
FOXTRAIL_DATABASE_URL  postgresql://foxtrail:<password>@<host>:5432/foxtrail?sslmode=require
DB_URL (DevLake)       postgres://foxtrail_devlake:<password>@<host>:5432/foxtrail?sslmode=require&search_path=devlake
```

Foxtrail's migration step asks for TLS from any database host other than `localhost`, `127.0.0.1` or `postgres`, so the database must accept TLS. RDS does.
