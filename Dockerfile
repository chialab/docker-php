ARG BASE_IMAGE=php:latest
FROM ${BASE_IMAGE}
LABEL maintainer="dev@chialab.io"

# Fix Debian 9 (Stretch), 10 (Buster) and 11 (Bullseye) source lists, because they have been moved to archive
# Paranoid people should manually download and verify the signing keys from https://ftp-master.debian.org/keys.html
RUN if [ "$(grep '^VERSION_ID=' /etc/os-release | cut -d '=' -f 2 | tr -d '"')" -lt "12" ]; then \
        sed -i -e 's/deb.debian.org/archive.debian.org/g' \
               -e 's/security.debian.org/archive.debian.org/g' \
               -e '/stretch-updates/d' \
               -e '/buster-updates/d' \
               -e '/bullseye-updates/d' /etc/apt/sources.list; \
        apt-get update && apt-get install -y --allow-unauthenticated debian-archive-keyring; \
    fi

# Download script to install PHP extensions and dependencies
ADD https://github.com/mlocati/docker-php-extension-installer/releases/latest/download/install-php-extensions /usr/local/bin/

RUN chmod +x /usr/local/bin/install-php-extensions

# PEAR < 1.10.18 can't read pecl.php.net responses anymore.
# PHP 8.6+ official images no longer bundle PEAR.
RUN if command -v pear; then pear upgrade --force https://pear.php.net/get/PEAR-1.10.18.tgz; fi

# retry: PECL sometimes replies "No releases available" on CI runners.
RUN retry() { for i in 1 2 3; do "$@" && return; sleep 10; done; return 1; }; \
    DEBIAN_FRONTEND=noninteractive apt-get update -q \
    && DEBIAN_FRONTEND=noninteractive apt-get install -qq -y \
      curl \
      git \
      zip unzip \
# iconv, mbstring and pdo_sqlite are omitted as they are already installed
    && PHP_EXTENSIONS=" \
      amqp \
      bcmath \
      bz2 \
      calendar \
      exif \
      gd \
      gettext \
      imagick \
      intl \
      ldap \
      memcached \
      mysqli \
      opcache \
      pdo_mysql \
      pdo_pgsql \
      pgsql \
      redis \
      soap \
      sockets \
      xsl \
      zip \
    " \
    # event 4 requires PHP 8.1, and install-php-extensions doesn't pick an older release for us.
    && case "$PHP_VERSION" in \
      5.6.*) PHP_EXTENSIONS="$PHP_EXTENSIONS event-3.2.0 mcrypt mysql";; \
      7.0.*|7.1.*) PHP_EXTENSIONS="$PHP_EXTENSIONS event-3.2.0 mcrypt";; \
      7.*|8.0.*) PHP_EXTENSIONS="$PHP_EXTENSIONS event-3.2.0";; \
      *) PHP_EXTENSIONS="$PHP_EXTENSIONS event";; \
    esac \
    # On PHP Debian 9 (Stretch) amqp has a dependency on libssh-dev, which pulls in
    # libssl1.0-dev, which conflicts with the libssl-dev version (1.1.0) needed by the
    # other extensions. Installing amqp on its own so that install-php-extensions
    # purges libssl1.0-dev before libssl-dev is installed for the rest.
    && if [ "${PHP_VERSION%%.*}" = "7" ]; then \
        retry install-php-extensions amqp \
        && retry install-php-extensions $(echo "$PHP_EXTENSIONS" | sed 's/amqp//'); \
    else \
        retry install-php-extensions $PHP_EXTENSIONS; \
    fi \
    && if command -v a2enmod; then a2enmod rewrite; fi

# Install Composer.
ENV PATH=$PATH:/root/composer/vendor/bin \
  COMPOSER_ALLOW_SUPERUSER=1 \
  COMPOSER_HOME=/root/composer
RUN cd /opt \
  # Download installer and check for its integrity.
  && curl -sSL https://getcomposer.org/installer > composer-setup.php \
  && curl -sSL https://composer.github.io/installer.sha384sum > composer-setup.sha384sum \
  && sha384sum --check composer-setup.sha384sum \
  # Install Composer 2.
  && php composer-setup.php --install-dir=/usr/local/bin --filename=composer --2 \
  # Remove installer files.
  && rm /opt/composer-setup.php /opt/composer-setup.sha384sum
