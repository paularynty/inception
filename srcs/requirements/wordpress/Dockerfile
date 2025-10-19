FROM alpine:3.21.4

RUN apk update && apk add \
	php83 php83-fpm php83-phar php83-curl php83-mysqli php83-iconv php83-json \
	mariadb-client wget bash

# Setup www-data user
RUN adduser -D -H -s /sbin/nologin -G www-data www-data

COPY ./conf/www.conf /etc/php83/php-fpm.d/www.conf

RUN mkdir -p /var/www/wp /var/www/html
WORKDIR /var/www/html

COPY ./tools/wordpress-script.sh /usr/local/bin/wordpress-script.sh
RUN chmod +x /usr/local/bin/wordpress-script.sh

EXPOSE 9000

ENTRYPOINT ["sh", "/usr/local/bin/wordpress-script.sh"]
