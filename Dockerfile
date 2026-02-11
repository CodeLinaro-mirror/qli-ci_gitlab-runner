# Use a specific Ubuntu version tag for better reproducibility
FROM ubuntu:20.04 

# Add metadata
LABEL maintainer="qswcct.devops@qti.qualcomm.com"

# Set environment variables in a single layer
ENV DEBIAN_FRONTEND=noninteractive \
    LANG=en_US.UTF-8 \
    LC_ALL=en_US.UTF-8

# Install system package dependencies
# - Group packages by purpose for better readability
# - Use --no-install-recommends to reduce image size
# - Clean up apt cache in the same layer to reduce image size
RUN apt-get update && apt-get install -y --no-install-recommends \
    # Build tools
    build-essential \
    chrpath \
    cpio \
    debianutils \
    diffstat \
    gcc \
    texinfo \
    # Version control
    git \
    # Utilities
    curl \
    file \
    gawk \
    iputils-ping \
    libegl1-mesa \
    liblz4-tool \
    libsdl1.2-dev \
    locales \
    mesa-common-dev \
    openssh-client \
    socat \
    sudo \
    unzip \
    vim \
    wget \
    xterm \
    xz-utils \
    zstd \
    # Python and dependencies
    pylint3 \
    python3 \
    python3-git \
    python3-jinja2 \
    python3-pexpect \
    python3-pip \
    python3-requests \
    python3-subunit \
    python3-yaml \
    # Testing
    libgtest-dev \
    && apt-get clean \
    && rm -rf /var/lib/apt/lists/* \
    # Set python to python3.8
    && update-alternatives --install /usr/bin/python python /usr/bin/python3.8 1 \
    # Generate locales
    && locale-gen en_US.UTF-8 \
    # Update default sh
    && ln -sf /bin/bash /bin/sh

# Install repo tool
RUN wget -qP /usr/local/bin https://storage.googleapis.com/git-repo-downloads/repo \
    && chmod a+x /usr/local/bin/repo

# Configure non-root user
ARG USER=codelinaro
ARG GROUP=codelinaro
ARG UID=2366345
ARG GID=2366345
ARG USER_HOME=/home/${USER}
ARG WORKDIR=${USER_HOME}/app

# Create user and directories in a single layer
RUN mkdir -p ${USER_HOME} ${WORKDIR} \
    && groupadd -g ${GID} ${GROUP} \
    && useradd -l -d ${USER_HOME} -u ${UID} -g ${GID} -s /bin/bash ${USER} \
    && chown ${UID}:${GID} ${USER_HOME} \
    && chown ${UID}:${GID} ${WORKDIR}

# Switch to non-root user
USER $USER
WORKDIR $WORKDIR

# Configure .gitconfig
RUN git config --global user.email $USER@codelinaro.com \
    && git config --global user.name $USER

# Clone notice generation script repository
RUN git clone https://git.codelinaro.org/clo/le/qcom-notice.git scripts

# Set the entrypoint
ENTRYPOINT ["/bin/bash", "./scripts/sync_build_gen_notice.sh"]