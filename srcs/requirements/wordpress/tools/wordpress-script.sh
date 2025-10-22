#!/bin/sh

set -u

echo "Setting up WordPress..."
echo "memory_limit = 512M" >> /etc/php83/php.ini

cd /var/www/html

if [ ! -f index.php ]; then
    wget https://wordpress.org/latest.tar.gz
    tar xfz latest.tar.gz --strip-components=1
    rm -f latest.tar.gz
fi

INIT_FLAG="/var/www/html/.wp_initialized"

# --------------------------------------------------------
# Load database credentials securely from Docker secrets
# --------------------------------------------------------
if [ -n "${WORDPRESS_DATABASE_PASSWORD_FILE:-}" ]; then
    WORDPRESS_DATABASE_PASSWORD=$(cat "$WORDPRESS_DATABASE_PASSWORD_FILE" | tr -d '\n')
fi

if [ -n "${WORDPRESS_ADMIN_PASSWORD_FILE:-}" ]; then
    WORDPRESS_ADMIN_PASSWORD=$(cat "$WORDPRESS_ADMIN_PASSWORD_FILE" | tr -d '\n')
fi

if [ -n "${WORDPRESS_USER_PASSWORD_FILE:-}" ]; then
    WORDPRESS_USER_PASSWORD=$(cat "$WORDPRESS_USER_PASSWORD_FILE" | tr -d '\n')
fi


WORDPRESS_DATABASE_USER="${WORDPRESS_DATABASE_USER:-wordpress}"
WORDPRESS_DATABASE_NAME="${WORDPRESS_DATABASE_NAME:-wordpress}"
WORDPRESS_DB_HOST="${WORDPRESS_DB_HOST:-mariadb}"

# --------------------------------------------------------
# Ensure WP-CLI is installed
# --------------------------------------------------------
if [ ! -x /usr/local/bin/wp ]; then
    echo "Downloading WP-CLI..."
    wget -q https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar -O /usr/local/bin/wp
    chmod +x /usr/local/bin/wp
fi

echo "Waiting for MariaDB to be ready..."
until mysql -h mariadb -u"$WORDPRESS_DATABASE_USER" -p"$WORDPRESS_DATABASE_PASSWORD" -e "SELECT 1;" >/dev/null 2>&1; do
    echo "MariaDB is unavailable - sleeping..."
    sleep 2
done
echo "MariaDB is up - continuing."

# --------------------------------------------------------
# WordPress setup (ignore errors to ensure PHP-FPM starts)
# --------------------------------------------------------
if [ ! -f "$INIT_FLAG" ]; then
    echo "Downloading and configuring WordPress..."
    {
        wp core download --allow-root

        wp config create \
            --dbname="$WORDPRESS_DATABASE_NAME" \
            --dbuser="$WORDPRESS_DATABASE_USER" \
            --dbpass="$WORDPRESS_DATABASE_PASSWORD" \
            --dbhost="mariadb" \
	    --path=/var/www/html \
	    --skip-check \
            --force \
            --allow-root

	CONFIG_PATH="/var/www/html/wp-config.php"
  	if ! grep -q "WP_HOME" "$CONFIG_PATH"; then
    		sed -i "/\/\* That's all, stop editing! Happy publishing. \*\//i define('WP_HOME', 'https://prynty.42.fr');\ndefine('WP_SITEURL', 'https://prynty.42.fr');" "$CONFIG_PATH"
  	fi

	until wp db check --path=/var/www/html > /dev/null 2>&1; do
		echo "Waiting for MariaDB to be ready..."
		sleep 2
	done

        wp core install \
            --url="https://prynty.42.fr" \
            --title="$WORDPRESS_TITLE" \
            --admin_user="$WORDPRESS_ADMIN_USER" \
            --admin_password="$WORDPRESS_ADMIN_PASSWORD" \
            --admin_email="$WORDPRESS_ADMIN_EMAIL" \
            --allow-root \
            --path=/var/www/html

        wp user create \
            --allow-root \
            "${WORDPRESS_USER:-user}" "${WORDPRESS_USER_EMAIL:-user@example.com}" \
            --user_pass="${WORDPRESS_USER_PASSWORD:-password}" \
	    --path=/var/www/html

	touch "$INIT_FLAG"

    } || echo "Warning: WordPress setup failed, continuing to start PHP-FPM..."
else
    echo "WordPress already installed."
fi

chown -R www-data:www-data /var/www/html

echo "Starting PHP-FPM in the foreground..."
exec php-fpm83 -F
