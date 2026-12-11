# -*- mode: ruby -*-
# Infraestructura WordPress en alta disponibilidad (4 capas) - Rafael Calvo Romero
#
# Las máquinas se definen en el orden en que deben crearse:
#   1. Nodos del clúster Galera  2. HAProxy  3. NFS + PHP-FPM  4. Servidores web  5. Balanceador
# Todas están en la red interna "redRafa" (172.16.10.0/24), a la que no llega el anfitrión.
# Solo el balanceador tiene un puerto mapeado (8080 del anfitrión -> 80 del balanceador).

# Si no existe .env se usan los valores de ejemplo de .env.example
ENV_FILE = File.exist?(".env") ? ".env" : ".env.example"

Vagrant.configure("2") do |config|
  config.vm.box = "debian/bookworm64"

  # Capa 4: clúster MariaDB Galera (tres nodos, 1 GB de RAM cada uno)
  nodos = [
    { nombre: "serverdatosRafa",  ip: "172.16.10.21", primero: "si" },
    { nombre: "serverdatos2Rafa", ip: "172.16.10.22", primero: "no" },
    { nombre: "serverdatos3Rafa", ip: "172.16.10.23", primero: "no" }
  ]

  nodos.each do |nodo|
    config.vm.define nodo[:nombre] do |m|
      m.vm.hostname = nodo[:nombre]
      m.vm.network "private_network", ip: nodo[:ip], virtualbox__intnet: "redRafa"
      m.vm.provider "virtualbox" do |vb|
        vb.name = nodo[:nombre]
        vb.memory = 1024
      end
      m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
      m.vm.provision "shell", path: "provision/basedatos.sh", args: [nodo[:nombre], nodo[:ip], nodo[:primero]]
    end
  end

  # Capa 3: balanceador de base de datos HAProxy
  config.vm.define "proxyBBDDRafa" do |m|
    m.vm.hostname = "proxyBBDDRafa"
    m.vm.network "private_network", ip: "172.16.10.20", virtualbox__intnet: "redRafa"
    m.vm.provider "virtualbox" do |vb|
      vb.name = "proxyBBDDRafa"
      vb.memory = 512
    end
    m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
    m.vm.provision "shell", path: "provision/haproxy.sh"
  end

  # Capa 2: servidor NFS + PHP-FPM
  config.vm.define "serverNFSRafa" do |m|
    m.vm.hostname = "serverNFSRafa"
    m.vm.network "private_network", ip: "172.16.10.13", virtualbox__intnet: "redRafa"
    m.vm.provider "virtualbox" do |vb|
      vb.name = "serverNFSRafa"
      vb.memory = 512
    end
    m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
    m.vm.provision "shell", path: "provision/nfs.sh"
  end

  # Capa 2: servidores web Nginx (mismo script para los dos)
  webs = [
    { nombre: "serverweb1Rafa", ip: "172.16.10.11" },
    { nombre: "serverweb2Rafa", ip: "172.16.10.12" }
  ]

  webs.each do |web|
    config.vm.define web[:nombre] do |m|
      m.vm.hostname = web[:nombre]
      m.vm.network "private_network", ip: web[:ip], virtualbox__intnet: "redRafa"
      m.vm.provider "virtualbox" do |vb|
        vb.name = web[:nombre]
        vb.memory = 512
      end
      m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
      m.vm.provision "shell", path: "provision/web.sh"
    end
  end

  # Capa 1: balanceador Nginx (única máquina expuesta)
  config.vm.define "balanceadorRafa" do |m|
    m.vm.hostname = "balanceadorRafa"
    m.vm.network "private_network", ip: "172.16.10.10", virtualbox__intnet: "redRafa"
    m.vm.network "forwarded_port", guest: 80, host: 8080
    m.vm.provider "virtualbox" do |vb|
      vb.name = "balanceadorRafa"
      vb.memory = 512
    end
    m.vm.provision "file", source: ENV_FILE, destination: "/tmp/.env"
    m.vm.provision "shell", path: "provision/balanceador.sh"
  end
end
