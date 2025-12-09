#!/bin/bash

# ==========================================
# Script de Instalação e Configuração phpIPAM
# Sistema: Debian 13 (Trixie)
# Suporte dinâmico a PHP (8.4, 8.2 etc)
# Autor: Gabriel Teixeira Consultoria
# ==========================================

set -e

echo "========================================"
echo "        INSTALAÇÃO DO phpIPAM           "
echo "           PARA DEBIAN 13               "
echo "========================================"

# === Solicitar senha do banco antes de qualquer instalação ===
read -s -p "Digite a senha para o usuário 'phpipam' no MariaDB: " PHPIPAM_DB_PASS
echo
echo "Senha recebida. Iniciando instalação..."

# === Etapa 1: Atualizar pacotes e instalar utilitários essenciais ===
apt update
apt install -y wget curl vim unzip net-tools gnupg2 ca-certificates lsb-release apt-transport-https

# === Etapa 2: Instalar e configurar NGINX ===
apt install -y nginx
sed -i 's/# server_tokens/server_tokens/' /etc/nginx/nginx.conf
systemctl restart nginx

# === Etapa 3: Instalar MariaDB ===
apt install -y mariadb-server mariadb-client

# === Etapa 4: Instalar PHP e extensões ===
apt install -y --no-install-recommends \
 php php-{fpm,cli,mysql,pear,gd,gmp,bcmath,mbstring,curl,xml,zip,json,pgsql}

# === Etapa 5: Detectar socket PHP-FPM (dinâmico para qualquer versão) ===
PHP_FPM_SOCKET=$(find /var/run/php/ -name "php*-fpm.sock" | head -n1)

if [ -z "$PHP_FPM_SOCKET" ]; then
  echo "⚠️ ERRO: Não foi possível localizar o socket do PHP-FPM. Verifique se o PHP-FPM está instalado."
  exit 1
fi

echo "✔️ Socket PHP detectado: $PHP_FPM_SOCKET"

# === Etapa 6: Configurar NGINX com socket detectado ===
mv /etc/nginx/sites-available/default /etc/nginx/sites-available/default.original

cat <<EOF > /etc/nginx/sites-available/default
server {
    listen 80;
    listen [::]:80;

    root /var/www/html;
    index index.php index.html index.htm;

    server_name _;

    location / {
        try_files \$uri \$uri/ =404;
    }

    location ~ \.php\$ {
        include snippets/fastcgi-php.conf;
        fastcgi_pass unix:${PHP_FPM_SOCKET};
    }
}
EOF

systemctl restart nginx

# === Etapa 7: Verificar NGINX e reiniciar PHP-FPM ===
nginx -t
systemctl restart nginx
systemctl restart $(basename "$PHP_FPM_SOCKET" | cut -d'-' -f1-2) || true

# === Etapa 8: Criar banco de dados phpIPAM ===
mysql -u root <<EOF
CREATE DATABASE phpipam;
GRANT ALL PRIVILEGES ON phpipam.* TO 'phpipam'@'localhost' IDENTIFIED BY '${PHPIPAM_DB_PASS}';
FLUSH PRIVILEGES;
EOF

# === Etapa 9: Baixar e instalar phpIPAM ===
cd /tmp
wget https://github.com/phpipam/phpipam/releases/download/v1.5.2/phpipam-v1.5.2.tgz
tar vxf phpipam-v1.5.2.tgz
mv phpipam /var/www/html/phpipam
cd /var/www/html/phpipam

# === Etapa 10: Configurar config.php ===
cp config.dist.php config.php

sed -i "s/\(\$db\['user'\] = \).*/\1\"phpipam\";/" config.php
sed -i "s/\(\$db\['pass'\] = \).*/\1\"${PHPIPAM_DB_PASS}\";/" config.php
sed -i "s/\(\$db\['name'\] = \).*/\1\"phpipam\";/" config.php
sed -i "s/\(\$db\['host'\] = \).*/\1\"localhost\";/" config.php

# === Etapa 11: Permitir versões de PHP não testadas ===
echo '$allow_untested_php_versions=true;' >> config.php

# === Etapa 12: Ajustar BASE do phpIPAM ===
sed -i 's|define(\x27BASE\x27, "\/");|define(\x27BASE\x27, "\/phpipam\/");|' config.php

# === Etapa 13: Garantir php-gmp e reiniciar tudo ===
apt install -y php-gmp
systemctl restart nginx
systemctl restart $(basename "$PHP_FPM_SOCKET" | cut -d'-' -f1-2) || true

echo "========================================"
echo "✅ phpIPAM instalado com sucesso!"
echo "🌐 Acesse via navegador: http://<IP_DO_SERVIDOR>/phpipam"
echo "========================================"
