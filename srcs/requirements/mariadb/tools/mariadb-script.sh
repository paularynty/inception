#!/bin/sh

# ---------------------------------------------------
# This script initializes and secures the MariaDB
# database on first launch, starts the MariaDB server 
# as the main process on every launch.
# ---------------------------------------------------

# To prevent a broken setup, this allows the process to exit if a command fails.
set -e

# --------------------------------------------------------
# Loads passwords from files into shell variables.
# Docker provides secrets as files, and the env variable
# holds the path to the file, and 'cat' reads the content.
# This is a secure way to handle credentials and prevent
# them from being exposed in the container environment or
# image layers.
# --------------------------------------------------------

if [ -n "$MYSQL_ROOT_PASSWORD_FILE" ]; then
	MYSQL_ROOT_PASSWORD=$(cat "$MYSQL_ROOT_PASSWORD_FILE")
fi

if [ -n "$WORDPRESS_DATABASE_PASSWORD_FILE" ]; then
	WORDPRESS_DATABASE_PASSWORD=$(cat "$WORDPRESS_DATABASE_PASSWORD_FILE")
fi

SOCKET_PATH="/run/mysqld/mysqld.sock"

echo "Setting up MariaDB directory..."

mkdir -p /run/mysqld
chown -R mysql:mysql /run/mysqld

# -----------------------------------------------------
# This block runs only if the database volume is empty.
# It checks for a core directory for MariaDB to create.
# This prevents wiping data on restart.
# -----------------------------------------------------

if [ ! -d "/var/lib/mysql/mysql" ]; then

	echo "Initializing MariaDB system tables..."
	chown -R mysql:mysql /var/lib/mysql
	mariadb-install-db --basedir=/usr --user=mysql --datadir=/var/lib/mysql > /dev/null

	echo "Creating WordPress database and user..."
	mysqld --user=mysql --datadir=/var/lib/mysql &
	pid="$!"

	# Wait for the temporary server to be ready for connections.
	# The server takes a moment to start, and attempting to connect
	# instantly would fail. This loop ensures we only proceed once
	# the database is fully up and running.

	timeout=30
	while ! mariadb-admin ping --socket=/run/mysqld/mysqld.sock -u root &> /dev/null; do
		timeout=$((timeout - 1))
		if [ $timeout -eq 0 ]; then
			echo "Failed to start up MariaDB." >&2
			exit 1
		fi
		sleep 0.5
	done

	mariadbd --bind-address=0.0.0.0 --port=3306 -u root --socket=/run/mysqld/mysqld.sock <<-EOF

	DELETE USER FROM mysql.user WHERE User = '';
	ALTER USER 'root'@'localhost' IDENTIFIED BY '${MYSQL_ROOT_PASSWORD}';
	CREATE DATABASE IF NOT EXISTS \`${WORDPRESS_DATABASE_NAME}\;
	CREATE USER IF NOT EXISTS '${WORDPRESS_DATABASE_USER}'@'%' IDENTIFIED BY '${WORDPRESS_DATABASE_PASSWORD}';
	GRANT ALL PRIVILEGES ON \`$WORDPRESS_DATABASE_NAME\`.* TO ${WORDPRESS_DATABASE_USER}'@'%';
	FLUSH PRIVILEGES;
EOF

	kill -s TERM "$pid"
	wait "$pid"
	echo "Successfully completed initial MariaDB setup."

else
	echo "MariaDB is already installed. Database and users are configured."
fi

echo "Starting MariaDB server..."
exec mysqld --user=mysql --datadir=/var/lib/mysql
