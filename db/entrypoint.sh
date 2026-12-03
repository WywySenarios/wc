#!/bin/sh
# Liquibase runner entrypoint for the wc database.
#
#   migrate (default)  run liquibase update once
#
# All connection args are passed on the CLI.
# There is no liquibase.properties file.

set -u

mode="${1:-migrate}"
case "$mode" in
migrate)
	db="${DATABASE_NAME:-wc}"
	url="jdbc:postgresql://${DATABASE_HOST}:${DATABASE_PORT:-5432}/${db}"
	# --search-path is required: Liquibase 4.29.x normalizes an absolute --changeLogFile by stripping the leading '/' and resolving it against the search path.
	# Consequence: "/changelog/wc.sql" can never be found.
	# Pass the directory as the search path and the file as a relative path.
	if ! liquibase --url="$url" \
		--username="${DATABASE_MIGRATOR_USERNAME}" --password="${DATABASE_MIGRATOR_PASSWORD}" \
		--search-path=/changelog \
		--changeLogFile=wc.sql \
		--defaultSchemaName=public update; then
		# releaseLocks must receive the SAME connection args,
		# else it targets the wrong DB and cannot clear the lock.
		liquibase --url="$url" \
			--username="${DATABASE_MIGRATOR_USERNAME}" --password="${DATABASE_MIGRATOR_PASSWORD}" \
			--search-path=/changelog \
			--changeLogFile=wc.sql releaseLocks || true
		exit 1
	fi
	;;
*)
	echo "unknown mode: $mode" >&2
	exit 2
	;;
esac
