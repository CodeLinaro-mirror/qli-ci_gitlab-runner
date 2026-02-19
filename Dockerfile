# Multi-stage Dockerfile for optimized Qualcomm Linux Integration builds
# Stage 1: Base image with common dependencies
FROM ubuntu:20.04 AS base

# Set non-interactive mode for apt
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8

# Install common dependencies that rarely change
RUN apt-get update && apt-get install -y --no-install-recommends \
    build-essential \
    ca-certificates \
    chrpath \
    cpio \
    curl \
    debianutils \
    diffstat \
    file \
    gawk \
    gcc \
    git \
    iputils-ping \
    libegl1-mesa \
    libsdl1.2-dev \
    locales \
    lz4 \
    make \
    python3 \
    python3-pip \
    python3-pexpect \
    python3-git \
    python3-jinja2 \
    socat \
    texinfo \
    unzip \
    wget \
    xterm \
    xz-utils \
    zstd \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && localedef -i en_US -c -f UTF-8 -A /usr/share/locale/locale.alias en_US.UTF-8 \
    && update-alternatives --install /usr/bin/python python /usr/bin/python3.8 1

# Stage 2: Builder with user setup
FROM base AS builder

# Define build arguments
ARG USER=lnxbuild
ARG UID=2366345
ARG GID=2366345

# Create user and group
RUN groupadd -g $GID $USER && \
    useradd -l -d /home/$USER -u $UID -g $GID -s /bin/bash $USER

# Create working directory and set permissions
RUN mkdir -p /home/$USER/app && \
    chown -R $USER:$USER /home/$USER

# Stage 3: Development tools and dependencies
FROM builder AS devtools

# Install additional development tools
RUN apt-get update && apt-get install -y --no-install-recommends \
    autoconf \
    automake \
    bison \
    flex \
    g++ \
    gcc-multilib \
    libtool \
    libxml2-utils \
    m4 \
    python3-setuptools \
    pylint3 \
    python3-requests \
    python3-subunit \
    python3-yaml \
    libgtest-dev \
    mesa-common-dev \
    openssh-client \
    sudo \
    vim \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    && rm -rf /tmp/* /var/tmp/*

# Install repo tool
RUN wget -qP /usr/local/bin https://storage.googleapis.com/git-repo-downloads/repo \
    && chmod a+x /usr/local/bin/repo

# Stage 4: Final image with build script
FROM devtools

# Set working directory
WORKDIR /home/$USER/app

# Copy build script
COPY --chown=$USER:$USER scripts/build.sh /home/$USER/scripts/build.sh
RUN chmod +x /home/$USER/scripts/build.sh

# Switch to non-root user
USER $USER

# Ensure PATH includes /usr/local/bin
ENV PATH="/usr/local/bin:${PATH}"

# Configure .gitconfig
RUN git config --global user.email $USER@codelinaro.com \
    && git config --global user.name $USER

# Add healthcheck
HEALTHCHECK --interval=30s --timeout=10s --start-period=5s --retries=3 \
  CMD ps aux | grep -q "[b]itbake" || exit 1

# Set entrypoint to build script
ENTRYPOINT ["/home/$USER/scripts/build.sh"]