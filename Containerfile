# Start from UBI9 image (upstream base, matches the upstream nvidia-tools image on RHCOS 10.2)
FROM --platform=$TARGETPLATFORM registry.access.redhat.com/ubi9/ubi:latest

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
        amd64) MFTTOOLARCH="x86_64";  CUDAARCH="x86_64"; MLXUPARCH="linux_x64";  DOCA_ARCH="x86_64"      ;; \
        arm64) MFTTOOLARCH="aarch64"; CUDAARCH="sbsa";   MLXUPARCH="linux_arm64";  DOCA_ARCH="arm64-sbsa" ;; \
        *) echo "Unsupported architecture: ${TARGETARCH}" && exit 1 ;; \
    esac && \
    dnf -y install https://dl.fedoraproject.org/pub/epel/epel-release-latest-9.noarch.rpm && \
    printf '[doca]\nname=DOCA Online Repo\nbaseurl=https://linux.mellanox.com/public/repo/doca/3.6.1/rhel9/%s/\nenabled=1\ngpgcheck=0\n' "${DOCA_ARCH}" > /etc/yum.repos.d/doca.repo && \
    dnf config-manager --add-repo https://developer.download.nvidia.com/compute/cuda/repos/rhel9/${CUDAARCH}/cuda-rhel9.repo && \
    dnf install -y \
        wget procps-ng pciutils yum jq iputils ethtool net-tools kmod systemd-udev \
        rpm-build gcc make git autoconf automake libtool \
        fio usbutils infiniband-diags libglvnd-opengl libibumad librdmacm \
        libxcb libxcb-devel libxkbcommon libxkbcommon-x11 pciutils-devel rdma-core-devel \
        xcb-util xcb-util-image xcb-util-keysyms xcb-util-renderutil xcb-util-wm \
        openmpi openssh-server openssh-clients \
        iperf3 bc hwloc zlib zlib-devel \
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
    mkdir -p /usr/lib64/openmpi && \
    ln -sfn /usr/mpi/gcc/openmpi-*/bin /usr/lib64/openmpi/bin && \
    ln -sfn /usr/mpi/gcc/openmpi-*/lib /usr/lib64/openmpi/lib && \
    ln -sfn /usr/mpi/gcc/openmpi-*/include /usr/lib64/openmpi/include && \
    ssh-keygen -A && \
    ssh-keygen -t rsa -N "" -f /root/.ssh/id_rsa && \
    cp /root/.ssh/id_rsa.pub /root/.ssh/authorized_keys && \
    chmod 600 /root/.ssh/authorized_keys && \
    /usr/local/sbin/install-rdma-tools.sh && \
    rm -rf /root/perftest /root/patchelf /root/nccl-rdma-sharp-plugins

# Make the NVIDIA Open MPI binaries reachable from a bare PATH for ssh spawns
RUN ln -sfn /usr/mpi/gcc/openmpi-*/bin/mpirun /usr/bin/mpirun && \
    ln -sfn /usr/mpi/gcc/openmpi-*/bin/mpicc /usr/bin/mpicc && \
    ln -sfn /usr/mpi/gcc/openmpi-*/bin/prted /usr/bin/prted && \
    ln -sfn /usr/mpi/gcc/openmpi-*/bin/prterun /usr/bin/prterun
# auth+account: container /etc/shadow is mode 000, PAM account phase fails
# for root. Publickey auth is all we use; pam_permit keeps it working.
RUN printf '%s\n' \
    "#%PAM-1.0" \
    "auth       substack     password-auth" \
    "auth       include      postlogin" \
    "account    required     pam_permit.so" \
    "password   include      password-auth" \
    "session    required     pam_permit.so" \
    "session    optional     pam_motd.so" \
    "session    include      password-auth" \
    "session    include      postlogin" \
    > /etc/pam.d/sshd
# doca-perftest dlopens /usr/lib/libcuda.so and /usr/lib is read-only
# in the pod; pre-create the links (driver provides the target at runtime).
RUN ln -sfn /usr/lib64/libcuda.so.1 /usr/lib/libcuda.so.1 && \
    ln -sfn /usr/lib64/libcuda.so /usr/lib/libcuda.so

# Make /usr/local/lib uniformly visible to every spawn path (mpirun-local forks
# and sshd-spawned ranks alike). .bashrc already exports it for interactive
# ssh sessions; this covers non-interactive spawns at the loader level.
RUN printf '/usr/local/lib\n' > /etc/ld.so.conf.d/00-local-lib.conf && ldconfig
# Uniform PATH/LD_LIBRARY_PATH for every process (image-level, not shell-rc-level).
ENV PATH=/root/.local/bin:/root/bin:/usr/share/Modules/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/usr/lib64/openmpi/bin:/root/nccl-tests/build
ENV LD_LIBRARY_PATH=/usr/lib:/usr/lib64:/usr/local/lib:/usr/lib64/openmpi/lib:/root/nccl-tests/build

# Run container entrypoint
ENTRYPOINT ["/usr/local/sbin/entrypoint.sh"]
