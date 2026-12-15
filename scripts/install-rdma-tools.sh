#!/bin/bash
#
# Wrapper script to install multiple RDMA tools:
# - Cuda toolkit
# - nccl-tests
# - perftest
# - RDMA Sharp Plugins
# 

set -e
set -o pipefail

# Install CUDA and libraries
dnf -y install cuda-toolkit libnccl libnccl-devel libnccl-static

# Export CUDA library paths
export LD_LIBRARY_PATH=/usr/local/cuda/lib64:$LD_LIBRARY_PATH
export LIBRARY_PATH=/usr/local/cuda/lib64:$LIBRARY_PATH

# Install NCCL Tests
export PATH=$PATH:/usr/lib64/openmpi/bin
export MPI_INC=/usr/lib64/openmpi/include
export C_INCLUDE_PATH="${MPI_INC}:${C_INCLUDE_PATH}"
export CPLUS_INCLUDE_PATH="${MPI_INC}:${CPLUS_INCLUDE_PATH}"

MPI_LIB_DIR=$(dirname "$(find /usr /opt -name 'libmpi.so.40' 2>/dev/null | head -n 1)")
export LD_LIBRARY_PATH="${MPI_LIB_DIR}:${LD_LIBRARY_PATH}"
echo "$MPI_LIB_DIR" > /etc/ld.so.conf.d/openmpi.conf
ldconfig

# Build perftest with the cuda libraries included
echo "$(date): Installing perftest"
git clone https://github.com/linux-rdma/perftest.git /root/perftest
cd /root/perftest
./autogen.sh
./configure CUDA_H_PATH=/usr/local/cuda/include/cuda.h
make -j
make install
echo "$(date): Done installing perftest"
echo ""

# Build nccl-tests with mpi support
echo "$(date): Installing nccl-tests"
git clone https://github.com/NVIDIA/nccl-tests.git /root/nccl-tests
cd /root/nccl-tests
make -j MPI=1 MPI_HOME=/usr/lib64/openmpi CUDA_HOME=/usr/local/cuda
echo "$(date): Done installing nccl-tests"
echo ""

# Patchelf required in arm64 before RDMA Sharp Plugins
echo "$(date): Installing patchelf"
git clone https://github.com/NixOS/patchelf.git /root/patchelf && cd /root/patchelf
./bootstrap.sh
./configure
make
make check
make install
echo "$(date): Done installing patchelf"
echo ""

# Build RDMA Sharp Plugins
echo "$(date): Installing nccl-rdma-sharp-plugins"
git clone https://github.com/Mellanox/nccl-rdma-sharp-plugins.git /root/nccl-rdma-sharp-plugins
cd /root/nccl-rdma-sharp-plugins
./autogen.sh
./configure --with-cuda=/usr/local/cuda
make
make install
echo "$(date): Done installing nccl-rdma-sharp-plugins"
echo ""
