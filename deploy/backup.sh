#!/bin/sh
# Dumps the database at startup and then once a day, and deletes dumps older than KEEP_DAYS.
umask 077
while true; do
  file="/backups/remote-$(date +%Y%m%d-%H%M%S).dump"
  if pg_dump -Fc -f "$file.partial"; then
    mv "$file.partial" "$file"
    echo "Saved $file"
    find /backups -name 'remote-*.dump' -mtime "+$KEEP_DAYS" -delete
    sleep 86400
  else
    rm -f "$file.partial"
    echo "Backup failed. Retrying in 5 minutes." >&2
    sleep 300
  fi
done
