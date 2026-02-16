FROM python:3.11-bookworm

ENV DEBIAN_FRONTEND=noninteractive
ENV OPENBLAS_DIR=/opt/openblas-ilp64

RUN apt-get update && apt-get install -y \
    build-essential \
    gfortran \
    git \
    wget \
    curl \
    pkg-config \
    ca-certificates \
    && rm -rf /var/lib/apt/lists/*

RUN pip install --upgrade pip setuptools wheel cython meson ninja
# -----------------------------
# Build OpenBLAS with ILP64
# -----------------------------
WORKDIR /tmp
RUN git clone https://github.com/OpenMathLib/OpenBLAS.git
WORKDIR /tmp/OpenBLAS

RUN make -j$(nproc) INTERFACE64=1 USE_OPENMP=0 NO_STATIC=1
RUN make PREFIX=${OPENBLAS_DIR} install

ENV LD_LIBRARY_PATH=${OPENBLAS_DIR}/lib:$LD_LIBRARY_PATH
ENV LIBRARY_PATH=${OPENBLAS_DIR}/lib:$LIBRARY_PATH
ENV CPATH=${OPENBLAS_DIR}/include:$CPATH

# -----------------------------
# Create pkg-config file for OpenBLAS
# -----------------------------
RUN mkdir -p ${OPENBLAS_DIR}/lib/pkgconfig && \
    echo "prefix=${OPENBLAS_DIR}" > ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "libdir=\${prefix}/lib" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "includedir=\${prefix}/include" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "Name: OpenBLAS" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "Description: OpenBLAS is an optimized BLAS library" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "Version: 0.3.27" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "Libs: -L\${libdir} -lopenblas" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc && \
    echo "Cflags: -I\${includedir}" >> ${OPENBLAS_DIR}/lib/pkgconfig/openblas.pc

# -----------------------------
# Configure NumPy to use ILP64 OpenBLAS
# -----------------------------
RUN mkdir -p /root/.config/numpy
RUN echo "[openblas]" > /root/.numpy-site.cfg && \
    echo "libraries = openblas" >> /root/.numpy-site.cfg && \
    echo "library_dirs = ${OPENBLAS_DIR}/lib" >> /root/.numpy-site.cfg && \
    echo "include_dirs = ${OPENBLAS_DIR}/include" >> /root/.numpy-site.cfg && \
    echo "runtime_library_dirs = ${OPENBLAS_DIR}/lib" >> /root/.numpy-site.cfg

ENV NPY_BLAS_ORDER=openblas
ENV NPY_LAPACK_ORDER=openblas
ENV PKG_CONFIG_PATH=${OPENBLAS_DIR}/lib/pkgconfig:$PKG_CONFIG_PATH
ENV NPY_USE_BLAS_ILP64=1

# -----------------------------
# Build NumPy (from source)
# -----------------------------
RUN pip install --no-binary=:all: numpy

# -----------------------------
# Build SciPy (from source)
# -----------------------------
# Set additional environment variables for SciPy build
ENV BLAS=${OPENBLAS_DIR}/lib/libopenblas.so
ENV LAPACK=${OPENBLAS_DIR}/lib/libopenblas.so
ENV LDFLAGS="-L${OPENBLAS_DIR}/lib"
ENV CFLAGS="-I${OPENBLAS_DIR}/include"
RUN pip install --no-binary=:all: scipy

# -----------------------------
# Build QuTiP with 64-bit indices
# -----------------------------
WORKDIR /tmp
RUN git clone https://github.com/qutip/qutip.git
WORKDIR /tmp/qutip

RUN pip install build
RUN python -m build --wheel \
    -C--global-option=build_ext \
    -C--global-option=--with-idxint-64

RUN pip install dist/*.whl

# -----------------------------
# Verification script
# -----------------------------
WORKDIR /workspace
RUN echo "import numpy as np" > test_ilp64.py && \
    echo "import scipy.linalg as la" >> test_ilp64.py && \
    echo "import qutip" >> test_ilp64.py && \
    echo "from qutip.core.data import csr" >> test_ilp64.py && \
    echo "" >> test_ilp64.py && \
    echo "print('NumPy intp size:', np.dtype(np.intp).itemsize)" >> test_ilp64.py && \
    echo "print('BLAS gemm:', la.get_blas_funcs('gemm'))" >> test_ilp64.py && \
    echo "print('QuTiP idxint dtype:', csr.idxint_dtype)" >> test_ilp64.py

CMD ["python", "test_ilp64.py"]
