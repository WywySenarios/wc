#!/bin/sh
# Liquibase runner entrypoint for the wc database.
#
#   migrate (default)  apply the core and tools changelogs once
#
# All connection args are passed on the CLI.
# There is no liquibase.properties file.

set -u

# run_update applies one changelog and releases its lock on failure.
run_update() {
	change_log="$1"
	# --search-path is required: Liquibase 4.29.x normalizes an absolute --changeLogFile by stripping the leading '/' and resolving it against the search path.
	# Consequence: "/changelog/wc.sql" can never be found.
	# Pass the directory as the search path and the file as a relative path.
	if ! liquibase --url="$url" \
		--username="${DATABASE_MIGRATOR_USERNAME}" --password="${DATABASE_MIGRATOR_PASSWORD}" \
		--search-path=/changelog \
		--changeLogFile="$change_log" \
		--defaultSchemaName=public update; then
		# releaseLocks must receive the SAME connection args,
		# else it targets the wrong DB and cannot clear the lock.
		liquibase --url="$url" \
			--username="${DATABASE_MIGRATOR_USERNAME}" --password="${DATABASE_MIGRATOR_PASSWORD}" \
			--search-path=/changelog \
			--changeLogFile="$change_log" releaseLocks || true
		return 1
	fi
}

mode="${1:-migrate}"
case "$mode" in
migrate)
	db="${DATABASE_NAME:-wc}"
	url="jdbc:postgresql://${DATABASE_HOST}:${DATABASE_PORT:-5432}/${db}"
	# Core first: the wc-tools FKs reference event_tool_call.
	run_update wc.sql || exit 1
	run_update tools.sql || exit 1
	;;
*)
	echo "unknown mode: $mode" >&2
	exit 2
	;;
esac
