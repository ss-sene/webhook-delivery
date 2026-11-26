# syntax=docker/dockerfile:1

# ---------------------------------------------------------------------------
# Base : PHP-FPM + extensions communes à tous les environnements
# ---------------------------------------------------------------------------
FROM php:8.5-fpm AS php_base

WORKDIR /app

COPY --from=ghcr.io/mlocati/php-extension-installer:2 /usr/bin/install-php-extensions /usr/local/bin/
COPY --from=composer/composer:2-bin /composer /usr/bin/composer

# hadolint ignore=DL3008
RUN <<EOF
    set -e
    apt-get update
    apt-get install -y --no-install-recommends \
        acl \
        file \
        git \
        libfcgi-bin \
        unzip
    install-php-extensions \
        apcu \
        intl \
        opcache \
        pdo_pgsql \
        redis \
        zip
    rm -rf /var/lib/apt/lists/*
EOF

ENV COMPOSER_ALLOW_SUPERUSER=1

COPY docker/php/conf.d/10-app.ini $PHP_INI_DIR/conf.d/
COPY docker/php/php-fpm.d/zz-app.conf /usr/local/etc/php-fpm.d/
COPY --chmod=755 docker/php/docker-entrypoint.sh /usr/local/bin/docker-entrypoint

HEALTHCHECK --interval=10s --timeout=3s --retries=3 --start-period=120s \
    CMD SCRIPT_NAME=/ping SCRIPT_FILENAME=/ping REQUEST_METHOD=GET \
        cgi-fcgi -bind -connect 127.0.0.1:9000 | grep -q pong || exit 1

ENTRYPOINT ["docker-entrypoint"]
CMD ["php-fpm"]

# ---------------------------------------------------------------------------
# Dev : Xdebug, php.ini de développement, code monté en volume
# ---------------------------------------------------------------------------
FROM php_base AS php_dev

ENV APP_ENV=dev \
    XDEBUG_MODE=off

RUN <<EOF
    set -e
    mv "$PHP_INI_DIR/php.ini-development" "$PHP_INI_DIR/php.ini"
    install-php-extensions xdebug
EOF

COPY docker/php/conf.d/20-app.dev.ini $PHP_INI_DIR/conf.d/

# ---------------------------------------------------------------------------
# Prod : dépendances installées et code embarqué dans l'image
# ---------------------------------------------------------------------------
FROM php_base AS php_prod

ENV APP_ENV=prod

RUN mv "$PHP_INI_DIR/php.ini-production" "$PHP_INI_DIR/php.ini"
COPY docker/php/conf.d/20-app.prod.ini $PHP_INI_DIR/conf.d/

COPY backend/composer.* backend/symfony.* ./
RUN composer install --no-cache --prefer-dist --no-dev --no-autoloader --no-scripts --no-progress

COPY backend/ ./
RUN <<EOF
    set -e
    mkdir -p var/cache var/log
    composer dump-autoload --classmap-authoritative --no-dev
    composer dump-env prod
    composer run-script --no-dev post-install-cmd
    chmod +x bin/console
EOF
