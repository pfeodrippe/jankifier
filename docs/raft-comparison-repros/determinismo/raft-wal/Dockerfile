# SPDX-License-Identifier: MIT
# raft-wal-node (node/): the real github.com/hashicorp/raft-wal at 8f01f25 behind a line of JSON.
# PATCH names a file of patches/ applied to the library first (the `fixed` profile's control).
FROM docker.io/library/golang:1.26.10-alpine AS build
ARG RAFT_WAL_COMMIT=8f01f259f80b98ba50efdd802798ed220ff7870e
ARG PATCH=
ENV CGO_ENABLED=0 GOTOOLCHAIN=local
RUN apk add --no-cache curl patch
RUN mkdir -p /raft-wal \
 && curl -fsSL "https://github.com/hashicorp/raft-wal/archive/${RAFT_WAL_COMMIT}.tar.gz" \
  | tar -xz -C /raft-wal --strip-components=1
COPY patches /patches
RUN if [ -n "$PATCH" ]; then patch -p1 -d /raft-wal < "/patches/$PATCH"; fi
COPY node /src
RUN cd /src && go mod edit -replace github.com/hashicorp/raft-wal=/raft-wal && go build -o /out/raft-wal-node .

FROM docker.io/library/debian:bookworm-slim
COPY --from=build /out/raft-wal-node /usr/local/bin/raft-wal-node
ENTRYPOINT ["/usr/local/bin/raft-wal-node"]
