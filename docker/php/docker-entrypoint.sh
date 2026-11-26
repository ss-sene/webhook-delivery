#!/bin/sh
set -e

# La préparation (dépendances, base, migrations) n'est faite que par le conteneur php-fpm.
# Les autres commandes (worker, composer, bin/console ...) s'exécutent directement.
if [ "$1" = "php-fpm" ]; then
	if [ -z "$(ls -A vendor 2>/dev/null)" ]; then
		composer install --prefer-dist --no-progress --no-interaction
	fi

	mkdir -p var/cache var/log

	if grep -q '^DATABASE_URL=' .env 2>/dev/null || [ -n "$DATABASE_URL" ]; then
		if [ -f bin/console ] && php bin/console list doctrine >/dev/null 2>&1; then
			echo 'Attente de la base de données...'
			ATTEMPTS_LEFT=60
			until [ $ATTEMPTS_LEFT -eq 0 ] || php bin/console dbal:run-sql -q 'SELECT 1' >/dev/null 2>&1; do
				sleep 1
				ATTEMPTS_LEFT=$((ATTEMPTS_LEFT - 1))
			done

			if [ $ATTEMPTS_LEFT -eq 0 ]; then
				echo 'La base de données est injoignable :' >&2
				php bin/console dbal:run-sql 'SELECT 1' >&2 || true
				exit 1
			fi
			echo 'Base de données prête.'

			if [ -n "$(find ./migrations -iname '*.php' -print -quit 2>/dev/null)" ]; then
				php bin/console doctrine:migrations:migrate --no-interaction --all-or-nothing
			fi
		fi
	fi
fi

exec docker-php-entrypoint "$@"
