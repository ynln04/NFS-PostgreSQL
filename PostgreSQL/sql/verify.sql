SELECT pg_is_in_recovery();
SHOW archive_mode;
SHOW archive_command;
SHOW synchronous_commit;
SHOW synchronous_standby_names;
SELECT application_name, client_addr, state, sync_state FROM pg_stat_replication;
SELECT archived_count, last_archived_wal, last_archived_time, failed_count, last_failed_time FROM pg_stat_archiver;
