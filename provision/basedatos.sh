#!/bin/bash
# Aprovisionamiento de un nodo del clúster MariaDB Galera.
# Uso: basedatos.sh <nombre_nodo> <ip_nodo> <primero si|no>
# El primer nodo arranca el clúster y crea la base de datos y los usuarios;
# los otros dos se unen a él y reciben los datos por replicación.

NOMBRE=$1
IP=$2
PRIMERO=$3

# Variables comunes (IP, usuarios, contraseñas)
source /tmp/.env

# 1. Instalación de MariaDB, Galera y rsync (método de sincronización SST)
apt-get update
apt-get install -y mariadb-server galera-4 rsync

# 2. Configuración de Galera. Se sobrescribe el fichero entero, así no se duplica nada
#    si el script se vuelve a ejecutar. bind-address hace que MariaDB solo escuche
#    en la IP de la red interna.
cat > /etc/mysql/mariadb.conf.d/60-galera.cnf <<EOF
[galera]
wsrep_on                 = ON
wsrep_provider           = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name       = "$CLUSTER_NAME"
wsrep_cluster_address    = "gcomm://$IP_DATOS1,$IP_DATOS2,$IP_DATOS3"
wsrep_node_name          = "$NOMBRE"
wsrep_node_address       = "$IP"
wsrep_sst_method         = rsync
binlog_format            = row
default_storage_engine   = InnoDB
innodb_autoinc_lock_mode = 2
bind-address             = $IP
EOF

# 3. Arranque del nodo dentro del clúster (solo si todavía no forma parte de él)
ESTADO=$(mysql -N -e "SHOW STATUS LIKE 'wsrep_ready'" | awk '{print $2}')

if [ "$ESTADO" != "ON" ]; then
  if [ "$PRIMERO" = "si" ]; then
    # El primer nodo crea el clúster
    systemctl stop mariadb
    galera_new_cluster
  else
    # El resto se une al clúster ya creado
    systemctl restart mariadb
  fi
fi

# 4. Base de datos y usuarios (solo en el primer nodo; Galera los replica a los demás)
if [ "$PRIMERO" = "si" ]; then
  mysql <<EOF
CREATE DATABASE IF NOT EXISTS $DB_NAME;
-- El usuario de WordPress solo puede entrar desde la IP de HAProxy
CREATE USER IF NOT EXISTS '$DB_USER'@'$IP_PROXY' IDENTIFIED BY '$DB_PASS';
GRANT ALL PRIVILEGES ON $DB_NAME.* TO '$DB_USER'@'$IP_PROXY';
-- Usuario sin privilegios que usa HAProxy para comprobar el estado del nodo
CREATE USER IF NOT EXISTS 'haproxy'@'$IP_PROXY';
FLUSH PRIVILEGES;
EOF
fi
