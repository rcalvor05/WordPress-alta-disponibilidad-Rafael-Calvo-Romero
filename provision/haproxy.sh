#!/bin/bash
# Aprovisionamiento del balanceador de base de datos HAProxy.
# Reparte las conexiones MySQL entre los tres nodos del clúster y deja
# de enviarlas al nodo que no responde a la comprobación de estado.

source /tmp/.env

# 1. Instalación
apt-get update
apt-get install -y haproxy

# 2. Configuración (se sobrescribe el fichero entero)
cat > /etc/haproxy/haproxy.cfg <<EOF
global
    log /dev/log local0
    user haproxy
    group haproxy
    daemon

defaults
    log     global
    mode    tcp
    option  tcplog
    timeout connect 5s
    timeout client  1m
    timeout server  1m

# Escucha en la red interna, en el puerto de MySQL
listen mariadb
    bind $IP_PROXY:3306
    mode tcp
    balance roundrobin
    # Comprueba cada nodo conectándose con el usuario haproxy
    option mysql-check user haproxy post-41
    server serverdatosRafa  $IP_DATOS1:3306 check
    server serverdatos2Rafa $IP_DATOS2:3306 check
    server serverdatos3Rafa $IP_DATOS3:3306 check
EOF

# 3. Reinicio del servicio
systemctl enable haproxy
systemctl restart haproxy
