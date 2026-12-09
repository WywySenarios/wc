# Build context is db/.
FROM liquibase/liquibase:4.29.2

# The base image shall end as USER liquibase:liquibase (uid 1001).
USER root

# Pin the PostgreSQL JDBC driver (the base image bundles no postgres driver).
# Version verified against Maven Central (2026-08-06).
ADD https://repo1.maven.org/maven2/org/postgresql/postgresql/42.7.13/postgresql-42.7.13.jar /liquibase/lib/postgresql-42.7.13.jar

COPY changelog/ /changelog/
COPY --from=wctools db/changelog/tools.sql /changelog/tools.sql
COPY entrypoint.sh /entrypoint.sh

RUN chmod +x /entrypoint.sh

USER 1001

ENTRYPOINT ["/entrypoint.sh"]
