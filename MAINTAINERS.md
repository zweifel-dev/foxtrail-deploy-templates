# Notes for maintainers

For the people who change these templates at Zweifel Tech. Customers don't need this page.

## Checks

`make check` runs the static checks; `make smoke-compose` and `make smoke-kind` build the image from `FOXTRAIL_SRC` (default `../foxtrail`) and run it. They need only Docker. `make help` lists them. `make check` also runs `terraform test` in each folder with a `tests/` folder (no cloud account needed).

## Wording in customer docs

Customers see one product. Call the parts Foxtrail, Foxtrail's code search, Foxtrail's delivery collector and PostgreSQL. Name zoekt or DevLake only where a reader types or sees the exact name (an image, a Secret, a container, a role or a variable), in code formatting. No em dashes: `scripts/check-public.sh` fails on them.
