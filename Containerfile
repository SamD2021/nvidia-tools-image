# Start from UBI10 image
FROM --platform=$TARGETPLATFORM registry.access.redhat.com/ubi10/ubi:latest

ARG TARGETARCH
ARG DOCA_STREAM=3.5
ARG MFTTOOLVER="4.38.0-134"
ARG MLXUPVER="4.36.0"

# Set work directory
WORKDIR /root

# Copy files with chmod
COPY --chmod=755 scripts/show_gids scripts/ibdev2netdev scripts/net-driver-mapping.sh scripts/iperf_server.sh scripts/iperf_client.sh scripts/install-rdma-tools.sh scripts/entrypoint.sh /usr/local/sbin/
COPY config-files/bashrc /root/.bashrc
COPY config-files/ssh-config /root/.ssh/config
COPY doca.repo /etc/yum.repos.d/

# Combined RUN to install packages, download files, configure ssh and other commands
RUN case "${TARGETARCH}" in \
        amd64) MFTTOOLARCH="x86_64";  CUDAARCH="x86_64"; MLXUPARCH="linux_x64"   ;; \
        arm64) MFTTOOLARCH="aarch64"; CUDAARCH="sbsa";   MLXUPARCH="linux_arm64" ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}" && exit 1 ;; \
    esac && \
    dnf -y install https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm && \
    mkdir -p /etc/dnf/vars && printf '%s\n' "${DOCA_STREAM}" > /etc/dnf/vars/doca_stream && \
    dnf config-manager --add-repo https://developer.download.nvidia.com/compute/cuda/repos/rhel10/${CUDAARCH}/cuda-rhel10.repo && \
    dnf install -y \
        wget procps-ng pciutils yum jq iputils ethtool net-tools kmod systemd-udev \
        rpm-build gcc make git autoconf automake libtool \
        fio usbutils infiniband-diags libglvnd-opengl libibumad librdmacm \
        libxcb libxcb-devel libxkbcommon libxkbcommon-x11 pciutils-devel rdma-core-devel \
        xcb-util xcb-util-image xcb-util-keysyms xcb-util-renderutil xcb-util-wm \
        openmpi openmpi-devel openssh-server openssh-clients libevent-devel pmix-devel \
        iperf3 bc hwloc \
        mlnx-tools && \
        dnf install -y --enablerepo=doca doca-perftest && \
    dnf clean all && \
    wget https://www.mellanox.com/downloads/MFT/mft-${MFTTOOLVER}-${MFTTOOLARCH}-rpm.tgz \
        https://www.mellanox.com/downloads/firmware/mlxup/${MLXUPVER}/SFX/${MLXUPARCH}/mlxup && \
    mv mlxup /usr/local/bin && \
    chmod +x /usr/local/bin/mlxup && \
    tar -xzf mft-${MFTTOOLVER}-${MFTTOOLARCH}-rpm.tgz && \
    rm -f mft-${MFTTOOLVER}-${MFTTOOLARCH}-rpm.tgz && \
    cd /root/mft-${MFTTOOLVER}-${MFTTOOLARCH}-rpm && \
    ./install.sh --without-kernel && \
    rm -rf /var/cache/dnf && \
    mkdir -p /nfsslow /nfsfast /lib/modules/$(uname -r) && \
    ln -s /usr/src/kernels/$(uname -r) /lib/modules/$(uname -r)/build && \
    ln -s $(ls -d /usr/include/openmpi-*) /usr/lib64/openmpi/include && \
    ssh-keygen -A && \
    ssh-keygen -t rsa -N "" -f /root/.ssh/id_rsa && \
    cp /root/.ssh/id_rsa.pub /root/.ssh/authorized_keys && \
    chmod 600 /root/.ssh/authorized_keys && \
    /usr/local/sbin/install-rdma-tools.sh && \
    rm -rf /root/perftest /root/patchelf /root/nccl-rdma-sharp-plugins

# PRRTE 3.0.4 (contains upstream fix for openpmix/prrte#1913:
# prted now registers --allow-run-as-root, which Open MPI always
# forwards to the remote daemon). RHEL10 ships PRRTE 3.0.2 which
# lacks the option in prted's table, so every root multi-node launch
# died with "unrecognized option". Replace the system libprrte with
# the fixed build; SONAME is unchanged (libprrte.so.3).
RUN wget -q https://github.com/openpmix/prrte/releases/download/v3.0.4/prrte-3.0.4.tar.gz && \
    echo "69bd0464a37e12f17d37c03fd71974a6826ef2a7fb32894b6f30569880939c43  prrte-3.0.4.tar.gz" | sha256sum -c - && \
    tar xzf prrte-3.0.4.tar.gz && \
    cd prrte-3.0.4 && \
    ./configure --prefix=/usr && \
    make -j$(nproc) && \
    cp -a src/.libs/libprrte.so.3.0.4 /usr/lib64/libprrte.so.3.0.2 && \
    ldconfig && \
    cd .. && rm -rf prrte-3.0.4 prrte-3.0.4.tar.gz

# Run container entrypoint
ENTRYPOINT ["/usr/local/sbin/entrypoint.sh"]
