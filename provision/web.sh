#!/bin/bash
# Aprovisionamiento de un servidor web Nginx (el mismo script para los dos).
# Monta WordPress por NFS desde serverNFS y envía el PHP a PHP-FPM por TCP.

source /tmp/.env

# 1. Instalación de Nginx y del cliente NFS
apt-get update
apt-get install -y nginx nfs-common

# 2. Montaje de la carpeta de WordPress al arrancar (solo se añade si no está ya)
mkdir -p /var/www/wordpress
if ! grep -q "/var/www/wordpress" /etc/fstab; then
  echo "$IP_NFS:/var/www/wordpress /var/www/wordpress nfs defaults,_netdev 0 0" >> /etc/fstab
fi
mount -a

# 3. Sitio de WordPress (se sobrescribe el fichero entero)
cat > /etc/nginx/sites-available/wordpress <<EOF
server {
    listen 80;
    server_name _;

    root /var/www/wordpress;
    index index.php;

    client_max_body_size 10M;

    # En los logs aparece la IP del visitante y no la del balanceador
    set_real_ip_from $IP_BALANCEADOR;
    real_ip_header X-Forwarded-For;

    # Cabecera con el nombre del servidor que da la respuesta
    add_header X-Servidor \$hostname always;

    location / {
        try_files \$uri \$uri/ /index.php?\$args;
    }

    # El código PHP se envía a PHP-FPM en serverNFS por un socket TCP
    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass $IP_NFS:9000;
    }
}
EOF

ln -sf /etc/nginx/sites-available/wordpress /etc/nginx/sites-enabled/wordpress
rm -f /etc/nginx/sites-enabled/default

systemctl restart nginx
