# Launchpad fork: UBI10 base (rhel10) to match the GB300 workers
FROM --platform=$TARGETPLATFORM registry.access.redhat.com/ubi10/ubi:latest

ARG TARGETARCH
ARG MFTTOOLVER="4.38.0-134"
ARG MLXUPVER="4.36.0"

# Set work directory
WORKDIR /root

# Copy files with chmod
COPY --chmod=755 scripts/show_gids scripts/ibdev2netdev scripts/net-driver-mapping.sh scripts/iperf_server.sh scripts/iperf_client.sh scripts/install-rdma-tools.sh scripts/entrypoint.sh /usr/local/sbin/
COPY config-files/bashrc /root/.bashrc
COPY config-files/ssh-config /root/.ssh/config

# Combined RUN to install packages, download files, configure ssh and other commands
RUN case "${TARGETARCH}" in \
        amd64) MFTTOOLARCH="x86_64";  CUDAARCH="x86_64"; MLXUPARCH="linux_x64"   ;; \
        arm64) MFTTOOLARCH="aarch64"; CUDAARCH="sbsa";   MLXUPARCH="linux_arm64" ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}" && exit 1 ;; \
    esac && \
    dnf -y install https://dl.fedoraproject.org/pub/epel/epel-release-latest-10.noarch.rpm && \
    printf '[doca-launchpad]\nname=NVIDIA DOCA partner repository (rhel10 aarch64)\nbaseurl=https://packages.redhat.com/api/pulp-content/partner-repositories/@partner-repos-nvidia-doca/ovs-doca-3.5/custom-1-aarch64/\nenabled=0\ngpgcheck=1\ngpgkey=https://partner-repositories.redhat.com/keys/RPM-GPG-KEY-redhat-partner-nvidia-doca-2 https://partner-repositories.redhat.com/keys/RPM-GPG-KEY-redhat-partner-nvidia-doca-3pq\n' > /etc/yum.repos.d/doca-launchpad.repo && \
    dnf config-manager --add-repo https://developer.download.nvidia.com/compute/cuda/repos/rhel10/${CUDAARCH}/cuda-rhel10.repo && \
    dnf install -y \
        wget procps-ng pciutils yum jq iputils ethtool net-tools kmod systemd-udev \
        rpm-build gcc make git autoconf automake libtool \
        fio usbutils infiniband-diags libglvnd-opengl libibumad librdmacm \
        libxcb libxcb-devel libxkbcommon libxkbcommon-x11 pciutils-devel rdma-core-devel \
        xcb-util xcb-util-image xcb-util-keysyms xcb-util-renderutil xcb-util-wm \
        openmpi openmpi-devel openssh-server openssh-clients \
        iperf3 bc hwloc \
        mlnx-tools && \
        dnf install -y --enablerepo=doca-launchpad doca-perftest && \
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

# Run container entrypoint
ENTRYPOINT ["/usr/local/sbin/entrypoint.sh"]
