# WordPress en alta disponibilidad en 4 capas (pila LEMP)

**Autor:** Rafael Calvo Romero · 2.º ASIR · IES Albarregas
**Módulo:** Implantación de Aplicaciones Web

**Screencast:** [enlace al vídeo](PONER_AQUI_EL_ENLACE)

---

## Índice

1. [Introducción](#1-introducción)
   1. [Esquema de la infraestructura](#11-esquema-de-la-infraestructura)
   2. [Direccionamiento IP](#12-direccionamiento-ip)
   3. [Estructura del repositorio](#13-estructura-del-repositorio)
2. [Requisitos y puesta en marcha](#2-requisitos-y-puesta-en-marcha)
3. [Instalación y configuración paso a paso](#3-instalación-y-configuración-paso-a-paso)
   1. [Vagrantfile](#31-vagrantfile)
   2. [Variables: fichero .env](#32-variables-fichero-env)
   3. [Capa 4: clúster MariaDB Galera](#33-capa-4-clúster-mariadb-galera)
   4. [Capa 3: HAProxy](#34-capa-3-haproxy)
   5. [Capa 2: servidor NFS y PHP-FPM](#35-capa-2-servidor-nfs-y-php-fpm)
   6. [Capa 2: servidores web Nginx](#36-capa-2-servidores-web-nginx)
   7. [Capa 1: balanceador Nginx](#37-capa-1-balanceador-nginx)
   8. [Personalización de WordPress](#38-personalización-de-wordpress)
4. [Comprobaciones](#4-comprobaciones)
5. [Cómo volver a arrancar el clúster Galera tras apagar todas las máquinas](#5-cómo-volver-a-arrancar-el-clúster-galera-tras-apagar-todas-las-máquinas)
6. [Problemas encontrados y soluciones](#6-problemas-encontrados-y-soluciones)
7. [Bibliografía](#7-bibliografía)

---

## 1. Introducción

En esta práctica se despliega el CMS **WordPress** sobre una infraestructura en **alta disponibilidad** de cuatro capas basada en una pila **LEMP** (Linux, Nginx, MariaDB y PHP). Toda la infraestructura se crea en local con **Vagrant** (box `debian/bookworm64`) y **VirtualBox**, y cada máquina se aprovisiona con un script de **Bash**. Basta con clonar el repositorio y ejecutar `vagrant up` para que todo quede funcionando sin hacer nada a mano.

Las capas son las siguientes:

| Capa | Función | Máquinas |
|------|---------|----------|
| 1 | Balanceador de carga Nginx, expuesto a la red pública | `balanceadorRafa` |
| 2 | Back-end: dos servidores web Nginx y un servidor NFS con PHP-FPM | `serverweb1Rafa`, `serverweb2Rafa`, `serverNFSRafa` |
| 3 | Balanceador de base de datos HAProxy | `proxyBBDDRafa` |
| 4 | Datos: clúster MariaDB Galera de tres nodos | `serverdatosRafa`, `serverdatos2Rafa`, `serverdatos3Rafa` |

Funcionamiento general:

- El anfitrión solo puede acceder al **balanceador**, a través del puerto **8080**, mapeado al puerto 80 de esa máquina.
- El balanceador reparte las peticiones entre los **dos servidores web**.
- Los servidores web montan por **NFS** la carpeta de WordPress que está en `serverNFSRafa` y envían el código PHP al **PHP-FPM** de esa misma máquina por un **socket TCP** (puerto 9000).
- WordPress se conecta a la base de datos **solo a través de HAProxy**, que reparte las conexiones entre los tres nodos del clúster Galera.

### 1.1. Esquema de la infraestructura

```
                     Anfitrión (Windows)
                http://localhost:8080
                           │  puerto mapeado 8080 -> 80
   ========================│=============================  Red pública (NAT)
                 ┌─────────┴─────────┐
   CAPA 1        │  balanceadorRafa  │  Nginx (balanceo)
                 │   172.16.10.10    │
                 └─────────┬─────────┘
   ========================│=============================  Red interna "redRafa"
                ┌──────────┴──────────┐                    172.16.10.0/24
   CAPA 2  ┌────┴───────────┐ ┌───────┴────────┐
           │ serverweb1Rafa │ │ serverweb2Rafa │  Nginx
           │  172.16.10.11  │ │  172.16.10.12  │
           └────┬───────────┘ └───────┬────────┘
                │   NFS (WordPress)   │
                │   PHP (TCP 9000)    │
                └──────────┬──────────┘
                   ┌───────┴────────┐
                   │ serverNFSRafa  │  NFS + PHP-FPM (WordPress)
                   │  172.16.10.13  │
                   └───────┬────────┘
                           │ MySQL (3306)
                   ┌───────┴────────┐
   CAPA 3          │ proxyBBDDRafa  │  HAProxy
                   │  172.16.10.20  │
                   └───────┬────────┘
             ┌─────────────┼─────────────┐
   CAPA 4 ┌──┴──────────┐ ┌┴────────────┐ ┌┴────────────┐
          │serverdatos  │ │serverdatos2 │ │serverdatos3 │  MariaDB Galera
          │   Rafa      │ │   Rafa      │ │   Rafa      │
          │172.16.10.21 │ │172.16.10.22 │ │172.16.10.23 │
          └─────────────┘ └─────────────┘ └─────────────┘
```

### 1.2. Direccionamiento IP

Todas las máquinas están en la red interna de VirtualBox `redRafa` (`172.16.10.0/24`). Es una red de tipo *intnet*, así que la máquina anfitriona no tiene interfaz en ella y no puede llegar a ninguna de estas IP.

| Máquina | IP red interna | RAM | Puerto mapeado |
|---------|----------------|-----|----------------|
| balanceadorRafa | 172.16.10.10 | 512 MB | 8080 → 80 |
| serverweb1Rafa | 172.16.10.11 | 512 MB | — |
| serverweb2Rafa | 172.16.10.12 | 512 MB | — |
| serverNFSRafa | 172.16.10.13 | 512 MB | — |
| proxyBBDDRafa | 172.16.10.20 | 512 MB | — |
| serverdatosRafa | 172.16.10.21 | 1 GB | — |
| serverdatos2Rafa | 172.16.10.22 | 1 GB | — |
| serverdatos3Rafa | 172.16.10.23 | 1 GB | — |

Además, Vagrant añade a cada máquina una primera interfaz NAT que solo usa para conectarse por SSH (`vagrant ssh`). Por eso `vagrant port` muestra en todas el puerto 22 de gestión, pero el único servicio publicado es el puerto 80 del balanceador.

### 1.3. Estructura del repositorio

```
.
├── Vagrantfile              # Definición de las 8 máquinas
├── .env.example             # Variables de ejemplo (sin contraseñas reales)
├── .gitattributes           # Fuerza finales de línea LF en scripts y .env
├── .gitignore               # Excluye .env y .vagrant/
├── README.md                # Este documento
├── capturas/                # Imágenes del documento
└── provision/
    ├── basedatos.sh         # Nodo del clúster MariaDB Galera
    ├── haproxy.sh           # Balanceador de base de datos
    ├── nfs.sh               # Servidor NFS + PHP-FPM + WordPress
    ├── web.sh               # Servidores web (el mismo para los dos)
    └── balanceador.sh       # Balanceador de carga Nginx
```

---

## 2. Requisitos y puesta en marcha

Requisitos en el equipo anfitrión:

- VirtualBox y Vagrant instalados.
- Unos **6 GB de RAM libres** (512 MB para cada máquina y 1 GB para cada nodo del clúster). Si el equipo va justo de memoria, se puede bajar `vb.memory = 1024` a `768` en los nodos del clúster dentro del `Vagrantfile`.

Puesta en marcha:

```bash
git clone <url-del-repositorio>
cd <carpeta-del-repositorio>
cp .env.example .env      # opcional: cambiar las contraseñas en .env
vagrant up
```

Si no existe el fichero `.env`, el `Vagrantfile` usa `.env.example`, de modo que `vagrant up` funciona directamente tras clonar el repositorio.

Al terminar, WordPress queda accesible desde el anfitrión en **http://localhost:8080**.

![vagrant up terminado](capturas/01-vagrant-up.png)

---

## 3. Instalación y configuración paso a paso

### 3.1. Vagrantfile

El `Vagrantfile` define las 8 máquinas con la box `debian/bookworm64`. Cada máquina tiene:

- Su nombre de host (`vm.hostname`) y su nombre en VirtualBox.
- Una interfaz en la red interna `redRafa` con IP fija (`virtualbox__intnet`).
- Su memoria RAM.
- Dos aprovisionamientos: primero se copia el fichero de variables a `/tmp/.env` y después se ejecuta el script de su papel.

```ruby
m.vm.network "private_network", ip: nodo[:ip], virtualbox__intnet: "redRafa"
...
m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
m.vm.provision "shell", path: "provision/basedatos.sh", args: [nodo[:nombre], nodo[:ip], nodo[:primero]]
```

**Orden de creación.** Vagrant crea las máquinas en el orden en que están definidas, y lo he elegido para que cada una encuentre lo que necesita:

1. `serverdatosRafa` (crea el clúster), `serverdatos2Rafa` y `serverdatos3Rafa` (se unen).
2. `proxyBBDDRafa`: el clúster ya existe y HAProxy puede comprobar los nodos.
3. `serverNFSRafa`: instala WordPress conectándose a la base de datos a través de HAProxy.
4. `serverweb1Rafa` y `serverweb2Rafa`: montan por NFS la carpeta que ya existe.
5. `balanceadorRafa`: los servidores web ya están funcionando.

Solo el balanceador tiene un puerto mapeado:

```ruby
m.vm.network "forwarded_port", guest: 80, host: 8080
```

### 3.2. Variables: fichero .env

Todas las IP, nombres de usuario y contraseñas están en un fichero `.env`. En el repositorio solo se sube `.env.example`, sin contraseñas reales; `.env` está en `.gitignore`. Cada script lo carga al principio con:

```bash
source /tmp/.env
```

Como el repositorio puede clonarse en Windows, el fichero `.gitattributes` obliga a que los scripts y el `.env` tengan finales de línea LF; si tuvieran CRLF, Bash no los interpretaría bien.

**Scripts reejecutables.** Todos los scripts se pueden volver a lanzar (`vagrant provision`) sin duplicar configuración: los ficheros de configuración se sobrescriben enteros con `cat > fichero`, las líneas que se añaden a un fichero (como la de `/etc/fstab`) se comprueban antes con `grep`, y las operaciones que solo deben hacerse una vez (crear el clúster, instalar WordPress, crear usuarios) van dentro de un `if` o usan `IF NOT EXISTS`.

### 3.3. Capa 4: clúster MariaDB Galera

Script: [`provision/basedatos.sh`](provision/basedatos.sh). Es el mismo para los tres nodos y recibe tres parámetros: nombre del nodo, su IP y si es el primero (`si`/`no`).

**1. Instalación.** Se instalan MariaDB, la librería de Galera y `rsync`, que es el método que se usa para copiar los datos a un nodo nuevo (SST):

```bash
apt-get install -y mariadb-server galera-4 rsync
```

**2. Configuración de Galera** en `/etc/mysql/mariadb.conf.d/60-galera.cnf`:

```ini
[galera]
wsrep_on                 = ON
wsrep_provider           = /usr/lib/galera/libgalera_smm.so
wsrep_cluster_name       = "clusterRafa"
wsrep_cluster_address    = "gcomm://172.16.10.21,172.16.10.22,172.16.10.23"
wsrep_node_name          = "serverdatosRafa"
wsrep_node_address       = "172.16.10.21"
wsrep_sst_method         = rsync
binlog_format            = row
default_storage_engine   = InnoDB
innodb_autoinc_lock_mode = 2
bind-address             = 172.16.10.21
```

- `wsrep_cluster_address` contiene los tres nodos del clúster.
- `binlog_format = row`, `InnoDB` e `innodb_autoinc_lock_mode = 2` son los valores que exige Galera.
- `bind-address` con la IP interna del nodo hace que MariaDB **escuche solo en la red interna** (este fichero se lee después de `50-server.cnf`, que tenía `127.0.0.1`).

**3. Arranque del clúster.** El primer nodo crea el clúster con `galera_new_cluster` y los otros dos se unen al reiniciar MariaDB con la nueva configuración. Antes se comprueba `wsrep_ready` para no hacerlo dos veces:

```bash
ESTADO=$(mysql -N -e "SHOW STATUS LIKE 'wsrep_ready'" | awk '{print $2}')
if [ "$ESTADO" != "ON" ]; then
  if [ "$PRIMERO" = "si" ]; then
    systemctl stop mariadb
    galera_new_cluster
  else
    systemctl restart mariadb
  fi
fi
```

**4. Base de datos y usuarios.** Solo se crean en el primer nodo; Galera los replica al resto:

```sql
CREATE DATABASE IF NOT EXISTS wordpress;
CREATE USER IF NOT EXISTS 'wpuser'@'172.16.10.20' IDENTIFIED BY '...';
GRANT ALL PRIVILEGES ON wordpress.* TO 'wpuser'@'172.16.10.20';
CREATE USER IF NOT EXISTS 'haproxy'@'172.16.10.20';
```

- El usuario de WordPress solo existe para la IP de **HAProxy** (`172.16.10.20`). Como HAProxy trabaja en modo TCP, los nodos ven las conexiones como si vinieran de su IP; si alguien intenta conectarse directamente a un nodo desde otra máquina, el acceso se deniega.
- El usuario `haproxy`, sin contraseña ni privilegios, solo sirve para que HAProxy compruebe que el nodo responde.

![Estado del clúster](capturas/05-estado-cluster.png)

### 3.4. Capa 3: HAProxy

Script: [`provision/haproxy.sh`](provision/haproxy.sh).

Se instala `haproxy` y se sustituye `/etc/haproxy/haproxy.cfg` por esta configuración:

```
listen mariadb
    bind 172.16.10.20:3306
    mode tcp
    balance roundrobin
    option mysql-check user haproxy post-41
    server serverdatosRafa  172.16.10.21:3306 check
    server serverdatos2Rafa 172.16.10.22:3306 check
    server serverdatos3Rafa 172.16.10.23:3306 check
```

- `mode tcp`: HAProxy reenvía las conexiones MySQL sin interpretarlas.
- `balance roundrobin`: reparte las conexiones por turnos entre los tres nodos.
- `option mysql-check` y `check`: cada pocos segundos comprueba que cada nodo responde iniciando sesión con el usuario `haproxy`. Si un nodo cae, deja de enviarle conexiones hasta que vuelva a responder.

### 3.5. Capa 2: servidor NFS y PHP-FPM

Script: [`provision/nfs.sh`](provision/nfs.sh). WordPress está **solo en esta máquina**, en `/var/www/wordpress`.

**1. Instalación** del servidor NFS, PHP-FPM con las extensiones que necesita WordPress, el cliente de MariaDB y `curl`:

```bash
apt-get install -y nfs-kernel-server php-fpm php-cli php-mysql php-gd php-curl \
  php-xml php-mbstring php-zip mariadb-client curl
```

**2. PHP-FPM por TCP.** En `/etc/php/8.2/fpm/pool.d/www.conf` se cambia el socket Unix por un socket TCP y se limita a los dos servidores web:

```ini
listen = 172.16.10.13:9000
listen.allowed_clients = 172.16.10.11,172.16.10.12
```

También se sube a 10 MB el tamaño máximo de subida en `php.ini` (`upload_max_filesize` y `post_max_size`) para poder subir imágenes.

**3. WordPress con WP-CLI.** Para que no haya que pasar por el instalador web, se usa WP-CLI, que descarga WordPress, crea el `wp-config.php` y lo instala:

```bash
sudo -u www-data wp core download --path=/var/www/wordpress
sudo -u www-data wp config create --path=/var/www/wordpress \
  --dbname=wordpress --dbuser=wpuser --dbpass=... --dbhost=172.16.10.20 ...
```

El `wp-config.php` queda **conectado a la base de datos a través de HAProxy** (`DB_HOST` = `172.16.10.20`) y **preparado para trabajar detrás de un balanceador** con estas líneas:

```php
if (isset($_SERVER['HTTP_X_FORWARDED_PROTO']) && $_SERVER['HTTP_X_FORWARDED_PROTO'] === 'https') {
    $_SERVER['HTTPS'] = 'on';
}
if (isset($_SERVER['HTTP_X_FORWARDED_HOST'])) {
    $_SERVER['HTTP_HOST'] = $_SERVER['HTTP_X_FORWARDED_HOST'];
}
```

**4. Exportación NFS** solo a los dos servidores web y con `root_squash` (el usuario `root` de los clientes se convierte en un usuario sin privilegios), en `/etc/exports`:

```
/var/www/wordpress 172.16.10.11(rw,sync,no_subtree_check,root_squash) 172.16.10.12(rw,sync,no_subtree_check,root_squash)
```

![PHP-FPM escuchando por TCP](capturas/04-php-fpm-tcp.png)

### 3.6. Capa 2: servidores web Nginx

Script: [`provision/web.sh`](provision/web.sh), el mismo para los dos servidores.

**1. Instalación** de `nginx` y `nfs-common`.

**2. Montaje por NFS al arrancar.** Se añade esta línea a `/etc/fstab` (solo si no estaba) y se monta con `mount -a`:

```
172.16.10.13:/var/www/wordpress /var/www/wordpress nfs defaults,_netdev 0 0
```

La opción `_netdev` indica que el montaje necesita la red, así que se hace cuando la red ya está levantada.

**3. Sitio de WordPress** en `/etc/nginx/sites-available/wordpress` (se elimina el sitio `default`):

```nginx
server {
    listen 80;
    root /var/www/wordpress;
    index index.php;
    client_max_body_size 10M;

    set_real_ip_from 172.16.10.10;
    real_ip_header X-Forwarded-For;

    add_header X-Servidor $hostname always;

    location / {
        try_files $uri $uri/ /index.php?$args;
    }

    location ~ \.php$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass 172.16.10.13:9000;
    }
}
```

- `fastcgi_pass` envía el PHP a PHP-FPM de `serverNFSRafa` por TCP. La ruta del fichero es la misma en las dos máquinas (`/var/www/wordpress`), así que PHP-FPM encuentra el script.
- `add_header X-Servidor $hostname` añade a **cada respuesta una cabecera con el nombre del servidor** que la ha dado.
- `set_real_ip_from` y `real_ip_header` hacen que, cuando la petición viene del balanceador, Nginx tome la IP de la cabecera `X-Forwarded-For`. Así, **en el log aparece la IP del visitante y no la del balanceador**.

![Sistemas de archivos montados](capturas/03-df-servidores-web.png)

### 3.7. Capa 1: balanceador Nginx

Script: [`provision/balanceador.sh`](provision/balanceador.sh).

Se instala `nginx` y se crea el sitio `/etc/nginx/sites-available/balanceador`:

```nginx
log_format balanceo '$remote_addr [$time_local] "$request" $status -> $upstream_addr';

upstream servidoresweb {
    server 172.16.10.11 max_fails=1 fail_timeout=10s;
    server 172.16.10.12 max_fails=1 fail_timeout=10s;
}

server {
    listen 80;
    client_max_body_size 10M;
    access_log /var/log/nginx/access.log balanceo;

    location / {
        proxy_pass http://servidoresweb;
        proxy_connect_timeout 2s;
        proxy_set_header Host $http_host;
        proxy_set_header X-Real-IP $remote_addr;
        proxy_set_header X-Forwarded-For $proxy_add_x_forwarded_for;
        proxy_set_header X-Forwarded-Proto $scheme;
    }
}
```

- `upstream` reparte las peticiones por turnos entre los dos servidores web.
- `max_fails=1 fail_timeout=10s` y `proxy_connect_timeout 2s`: si un servidor no responde, la petición pasa al otro y el servidor caído deja de recibir peticiones durante 10 segundos; pasado ese tiempo se vuelve a probar, de modo que cuando se recupera vuelve a recibir peticiones.
- El formato de log `balanceo` añade `$upstream_addr`, así que **el log muestra a qué servidor web se ha enviado cada petición**.
- Las cabeceras `X-Forwarded-For` y `X-Forwarded-Proto` llevan a los servidores web y a WordPress la IP del visitante y el protocolo original.

![Log del balanceador](capturas/08-log-balanceador.png)

### 3.8. Personalización de WordPress

Desde el mismo script `nfs.sh`, WP-CLI instala WordPress y lo personaliza:

- **Título** con mi nombre: «WordPress de Rafael Calvo Romero».
- **Tema** distinto del que trae por defecto: `twentytwentyfour`.
- **Una entrada propia**: «Primera entrada de Rafa».

```bash
wp core install --url="http://localhost:8080" --title="WordPress de Rafael Calvo Romero" ...
wp post create --post_status=publish --post_title="Primera entrada de Rafa" ...
wp theme activate twentytwentyfour
```

![WordPress desde el anfitrión](capturas/07-wordpress-anfitrion.png)

---

## 4. Comprobaciones

Comandos usados para comprobar el funcionamiento (los mismos que aparecen en el screencast).

**Estado de las máquinas y puertos mapeados** (desde el anfitrión):

```bash
vagrant status
vagrant port balanceadorRafa
```

![vagrant status y vagrant port](capturas/02-vagrant-status-port.png)

**Ping entre máquinas** (desde cada máquina a las demás):

```bash
vagrant ssh serverweb1Rafa -c "for ip in 10 11 12 13 20 21 22 23; do ping -c1 172.16.10.\$ip; done"
```

**Sistemas de archivos montados** en los servidores web:

```bash
df -h
```

**PHP-FPM escuchando por TCP** en `serverNFSRafa`:

```bash
sudo ss -tlnp
```

**Estado del clúster** en cada nodo (tamaño 3, `Primary` y `Synced`):

```bash
sudo mysql -e "SHOW STATUS WHERE Variable_name IN ('wsrep_cluster_size','wsrep_cluster_status','wsrep_local_state_comment')"
```

**Acceso a la base de datos a través de HAProxy** desde `serverNFSRafa` (cada conexión responde un nodo distinto) y acceso denegado directo a un nodo:

```bash
mysql -h 172.16.10.20 -u wpuser -p -e "SELECT @@hostname"
mysql -h 172.16.10.21 -u wpuser -p        # acceso denegado
```

![Conexiones a través de HAProxy](capturas/06-haproxy.png)

**Cabecera con el servidor que responde** (desde el anfitrión) y log del balanceador:

```bash
curl -I http://localhost:8080
sudo tail /var/log/nginx/access.log      # en balanceadorRafa
```

**Caída de un servidor web:**

```bash
vagrant halt serverweb1Rafa
vagrant up serverweb1Rafa
```

**Caída de un nodo del clúster:**

```bash
vagrant halt serverdatos3Rafa
vagrant up serverdatos3Rafa
```

Al volver a arrancar, el nodo se une solo al clúster (los otros dos siguen en marcha) y recibe las entradas publicadas mientras estaba apagado.

---

## 5. Cómo volver a arrancar el clúster Galera tras apagar todas las máquinas

Si se apagan **todos** los nodos (`vagrant halt`), el clúster deja de existir: al arrancar, cada nodo intenta unirse a un clúster que no está en marcha y MariaDB no arranca. Hay que volver a crearlo desde el nodo que tenga los datos más recientes:

1. Arrancar las máquinas: `vagrant up` (los nodos se encienden, aunque MariaDB no arranque en ellos).
2. En cada nodo, mirar el fichero `grastate.dat`:

   ```bash
   sudo cat /var/lib/mysql/grastate.dat
   ```

   El nodo que se apagó el último tiene `safe_to_bootstrap: 1`. Ese es el que tiene los datos más recientes.

3. En ese nodo, crear de nuevo el clúster:

   ```bash
   sudo galera_new_cluster
   ```

4. En los otros dos nodos, arrancar MariaDB para que se unan:

   ```bash
   sudo systemctl start mariadb
   ```

5. Comprobar que `wsrep_cluster_size` vuelve a ser 3.

Si ningún nodo tiene `safe_to_bootstrap: 1` (por ejemplo, tras un apagado brusco), se ejecuta en cada nodo `sudo galera_recovery` para ver su posición (`seqno`), se elige el que tenga el número mayor, se pone `safe_to_bootstrap: 1` en su `grastate.dat` y se sigue desde el paso 3.

---

## 6. Problemas encontrados y soluciones

| Problema | Solución |
|----------|----------|
| Al clonar el repositorio en Windows, Git puede convertir los finales de línea a CRLF y Bash no interpreta bien el `.env`. | Fichero `.gitattributes` que fuerza LF en `*.sh` y `.env*`. |
| El profesor clona el repositorio y no tiene `.env` (solo `.env.example`), así que `vagrant up` fallaría al copiarlo. | El `Vagrantfile` usa `.env.example` si no existe `.env`. |
| Nginx limita las subidas a 1 MB y PHP a 2 MB, así que no se podían subir imágenes normales a WordPress. | `client_max_body_size 10M` en el balanceador y en los servidores web, y `upload_max_filesize`/`post_max_size` a 10 MB en PHP. |
| En los logs de los servidores web aparecía la IP del balanceador. | Módulo *real IP* de Nginx: `set_real_ip_from` + `real_ip_header X-Forwarded-For`. |
| En el primer `vagrant up`, WordPress no se descargó y la web daba error 403: `wp core download --locale=es_ES` fallaba con «The requested locale (es_ES) was not found» porque todavía no estaba publicada la traducción para la última versión. | Descargar WordPress sin la opción `--locale` y volver a aprovisionar solo esa máquina con `vagrant provision serverNFSRafa`. |
| Tras apagar todas las máquinas, MariaDB no arranca en ningún nodo. | Es el comportamiento normal de Galera; se arranca el clúster como se explica en el apartado 5. |

<!-- Añadir aquí cualquier otro problema que aparezca al desplegar y grabar el vídeo. -->

---

## 7. Bibliografía

- Vagrant. *Documentación oficial*: https://developer.hashicorp.com/vagrant/docs
- MariaDB. *Galera Cluster*: https://mariadb.com/kb/en/galera-cluster/
- MariaDB. *Getting Started with MariaDB Galera Cluster*: https://mariadb.com/kb/en/getting-started-with-mariadb-galera-cluster/
- Galera Cluster. *Restarting the Cluster*: https://galeracluster.com/library/documentation/crash-recovery.html
- HAProxy. *Configuration Manual*: https://docs.haproxy.org/
- Nginx. *Using nginx as HTTP load balancer*: https://nginx.org/en/docs/http/load_balancing.html
- Nginx. *Module ngx_http_realip_module*: https://nginx.org/en/docs/http/ngx_http_realip_module.html
- WP-CLI. *Commands*: https://developer.wordpress.org/cli/commands/
- WordPress. *Administration Over SSL / behind a proxy*: https://developer.wordpress.org/advanced-administration/security/https/
- Debian Wiki. *NFS Server Setup*: https://wiki.debian.org/NFSServerSetup
- Apuntes del módulo: pila LEMP y Vagrant (Moodle del IES Albarregas).

**Uso de herramientas de IA:**

- **Claude (Anthropic)**, modelo Claude Opus 5.5, el 11/12/2026: para redactar el borrador de los scripts de aprovisionamiento, el `Vagrantfile` y este documento técnico, que después he revisado, probado y corregido.
