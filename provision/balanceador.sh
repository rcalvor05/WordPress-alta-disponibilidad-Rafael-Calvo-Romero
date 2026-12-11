#!/bin/bash
# Aprovisionamiento del balanceador de carga Nginx (única máquina expuesta).
# Reparte las peticiones entre los dos servidores web y deja de enviarlas
# al que no responde.

source /tmp/.env

# 1. Instalación
apt-get update
apt-get install -y nginx

# 2. Configuración del balanceo (se sobrescribe el fichero entero)
cat > /etc/nginx/sites-available/balanceador <<EOF
# Formato de log que muestra a qué servidor web se ha enviado cada petición
log_format balanceo '\$remote_addr [\$time_local] "\$request" \$status -> \$upstream_addr';

upstream servidoresweb {
    # Si un servidor falla, se deja de usar durante 10 segundos
    server $IP_WEB1 max_fails=1 fail_timeout=10s;
    server $IP_WEB2 max_fails=1 fail_timeout=10s;
}

server {
    listen 80;
    server_name _;

    client_max_body_size 10M;
    access_log /var/log/nginx/access.log balanceo;

    location / {
        proxy_pass http://servidoresweb;
        proxy_connect_timeout 2s;
        proxy_set_header Host \$http_host;
        proxy_set_header X-Real-IP \$remote_addr;
        proxy_set_header X-Forwarded-For \$proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto \$scheme;
    }
}
EOF

ln -sf /etc/nginx/sites-available/balanceador /etc/nginx/sites-enabled/balanceador
rm -f /etc/nginx/sites-enabled/default

systemctl restart nginx
