#!/bin/bash
# Aprovisionamiento del servidor NFS + PHP-FPM.
# Aquí está WordPress (/var/www/wordpress), que se exporta por NFS a los dos
# servidores web. PHP-FPM ejecuta el código PHP que le envían los servidores web.

source /tmp/.env

# 1. Instalación de NFS, PHP-FPM con las extensiones que usa WordPress,
#    cliente MariaDB (para conectar a la base de datos a través de HAProxy) y curl
apt-get update
apt-get install -y nfs-kernel-server php-fpm php-cli php-mysql php-gd php-curl \
  php-xml php-mbstring php-zip mariadb-client curl

# 2. PHP-FPM escuchando por TCP y aceptando solo a los dos servidores web
sed -i "s|^listen = .*|listen = $IP_NFS:9000|" /etc/php/8.2/fpm/pool.d/www.conf
sed -i "s|^;\?listen.allowed_clients = .*|listen.allowed_clients = $IP_WEB1,$IP_WEB2|" /etc/php/8.2/fpm/pool.d/www.conf

# Tamaño máximo de subida de ficheros (para poder subir imágenes a WordPress)
sed -i "s|^upload_max_filesize = .*|upload_max_filesize = 10M|" /etc/php/8.2/fpm/php.ini
sed -i "s|^post_max_size = .*|post_max_size = 10M|" /etc/php/8.2/fpm/php.ini

systemctl restart php8.2-fpm

# 3. WP-CLI para descargar, configurar e instalar WordPress sin hacerlo a mano
if [ ! -f /usr/local/bin/wp ]; then
  curl -o /usr/local/bin/wp https://raw.githubusercontent.com/wp-cli/builds/gh-pages/phar/wp-cli.phar
  chmod +x /usr/local/bin/wp
fi

# 4. Descarga de WordPress
mkdir -p /var/www/wordpress
chown www-data:www-data /var/www/wordpress

if [ ! -f /var/www/wordpress/wp-load.php ]; then
  sudo -u www-data wp core download --path=/var/www/wordpress
fi

# 5. wp-config.php conectado a la base de datos a través de HAProxy y
#    preparado para trabajar detrás de un balanceador
if [ ! -f /var/www/wordpress/wp-config.php ]; then
  sudo -u www-data wp config create --path=/var/www/wordpress \
    --dbname="$DB_NAME" --dbuser="$DB_USER" --dbpass="$DB_PASS" --dbhost="$IP_PROXY" \
    --extra-php <<'PHP'
// Detrás del balanceador: respetar el protocolo y el host originales
if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
if (isset($_SERVER['HTTP_X_FORWARDED_HOST'])) {
    $_SERVER['HTTP_HOST'] = $_SERVER['HTTP_X_FORWARDED_HOST'];
}
PHP
fi

# 6. Instalación y personalización de WordPress (título, tema y una entrada propia)
if ! sudo -u www-data wp core is-installed --path=/var/www/wordpress; then
  sudo -u www-data wp core install --path=/var/www/wordpress \
    --url="$WP_URL" --title="$WP_TITLE" \
    --admin_user="$WP_ADMIN" --admin_password="$WP_ADMIN_PASS" \
    --admin_email="$WP_ADMIN_EMAIL" --skip-email

  sudo -u www-data wp post create --path=/var/www/wordpress --post_status=publish \
    --post_title="Primera entrada de Rafa" \
    --post_content="WordPress desplegado en alta disponibilidad en cuatro capas: balanceador Nginx, dos servidores web, NFS con PHP-FPM, HAProxy y un clúster MariaDB Galera de tres nodos."
fi

if ! sudo -u www-data wp theme is-installed "$WP_THEME" --path=/var/www/wordpress; then
  sudo -u www-data wp theme install "$WP_THEME" --path=/var/www/wordpress
fi
sudo -u www-data wp theme activate "$WP_THEME" --path=/var/www/wordpress

# 7. Exportación NFS solo a los dos servidores web, con root_squash
#    (se sobrescribe el fichero entero para no duplicar líneas)
echo "/var/www/wordpress $IP_WEB1(rw,sync,no_subtree_check,root_squash) $IP_WEB2(rw,sync,no_subtree_check,root_squash)" > /etc/exports

exportfs -ra
systemctl enable nfs-kernel-server
systemctl restart nfs-kernel-server
