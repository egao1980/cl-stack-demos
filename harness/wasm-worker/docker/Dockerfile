# Toolchain for the WebAssembly feasibility study (cl-stack#1473).
# Emscripten at the version Miser's CI uses, plus a host C compiler and SBCL
# (Miser's bootstrap host). Nothing is installed outside the container.
FROM emscripten/emsdk:4.0.20
RUN apt-get update -qq \
 && apt-get install -y --no-install-recommends sbcl build-essential brotli gzip ca-certificates curl \
 && rm -rf /var/lib/apt/lists/*
WORKDIR /work
