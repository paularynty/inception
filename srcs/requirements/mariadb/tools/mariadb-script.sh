#!/bin/sh

set -e

# --------------------------------------------------------
# Read credentials securely from Docker secrets (if present)
# --------------------------------------------------------

if [ -n "$MARIADB_ROOT_PASSWORD_FILE" ]; then
    MARIADB_ROOT_PASSWORD=$(cat "$MARIADB_ROOT_PASSWORD_FILE")
fi

if [ -n "$WORDPRESS_DATABASE_PASSWORD_FILE" ]; then
    WORDPRESS_DATABASE_PASSWORD=$(cat "$WORDPRESS_DATABASE_PASSWORD_FILE")
fi

SOCKET_PATH="/run/mysqld/mysqld.sock"
DATADIR="/var/lib/mysql"
INIT_FLAG="$DATADIR/.init"

echo "Setting up MariaDB directory..."
mkdir -p "$DATADIR" /run/mysqld
chown -R mysql:mysql "$DATADIR" /run/mysqld

# --------------------------------------------------------
# Sanity check for missing system tables
# --------------------------------------------------------
if [ -f "$INIT_FLAG" ] && [ ! -d "$DATADIR/mysql" ]; then
    echo "⚠️  Detected missing system tables in $DATADIR."
    echo "    This usually happens when the data volume is empty or corrupted."
    echo "    Reinitializing MariaDB system tables..."
    rm -rf "$DATADIR"/*
    mariadb-install-db --user=mysql --datadir="$DATADIR" > /dev/null
    echo "    ✅ System tables recreated successfully."
fi

# --------------------------------------------------------
# Clean up any stale PID or socket files BEFORE starting MariaDB
# --------------------------------------------------------
echo "Cleaning up any stale MariaDB PID or socket files..."
rm -f /var/lib/mysql/*.pid "$SOCKET_PATH"

# --------------------------------------------------------
# First-time initialization logic
# --------------------------------------------------------
if [ ! -f "$INIT_FLAG" ]; then
    echo "Initializing MariaDB system tables..."
    mariadb-install-db --user=mysql --datadir="$DATADIR" > /dev/null
    
    echo "Starting temporary MariaDB server..."
    mariadbd --user=mysql --datadir="$DATADIR" --skip-networking --socket="$SOCKET_PATH" &

    # Wait for socket file to appear
    timeout=30
    while [ ! -S "$SOCKET_PATH" ]; do
        timeout=$((timeout - 1))
        if [ $timeout -eq 0 ]; then
            echo "Temporary MariaDB socket never appeared!" >&2
            kill "$!"
            exit 1
        fi
        sleep 1
    done

    # Wait for temporary server startup
    while ! mariadb-admin --socket="$SOCKET_PATH" ping &>/dev/null; do
        echo "Pinging MariaDB..."
        sleep 1
    done

    echo "Creating WordPress database and user..."
    mariadb --socket="$SOCKET_PATH" -u root <<-EOSQL
	
	# Remove anonymous users
	DELETE FROM mysql.user WHERE User='';

	# Set root password and disable unix_socket authentication
	ALTER USER 'root'@'localhost' IDENTIFIED BY '${MARIADB_ROOT_PASSWORD}';

	# Create WordPress DB and user
        CREATE DATABASE IF NOT EXISTS \`${WORDPRESS_DATABASE_NAME}\`;
        CREATE USER IF NOT EXISTS '${WORDPRESS_DATABASE_USER}'@'%' IDENTIFIED BY '${WORDPRESS_DATABASE_PASSWORD}';
        GRANT ALL PRIVILEGES ON \`${WORDPRESS_DATABASE_NAME}\`.* TO '${WORDPRESS_DATABASE_USER}'@'%';
        FLUSH PRIVILEGES;
EOSQL

    echo "Shutting down temporary MariaDB server..."
    kill "$!"
    wait "$!" 2>/dev/null || true

    touch "$INIT_FLAG"
    echo "✅ Successfully completed initial MariaDB setup."
else
    echo "MariaDB is already installed. Database and users are configured."
fi

# --------------------------------------------------------
# Final cleanup before main startup
# --------------------------------------------------------
echo "Cleaning up any stale MariaDB PID or socket files (final check)..."
rm -f /var/lib/mysql/*.pid "$SOCKET_PATH"

echo "Starting MariaDB server (final)..."
exec mariadbd \
    --user=mysql \
    --datadir="$DATADIR" \
    --socket="$SOCKET_PATH" \
    --bind-address=0.0.0.0 \
    --port=3306
