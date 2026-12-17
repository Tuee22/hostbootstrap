# check=skip=InvalidDefaultArgInFrom
#
# The routed fixture service image: the note service the routed service proof deploys. It is built
# from the published base image, whose warm store usually holds every dependency; a miss resolves
# and builds normally, so the install below does not run offline. Every instruction is exec-form,
# so no interpreter text enters the image. The binary is materialized with `dd` and `chmod` for the
# reason the worked demo's Dockerfile records: a copy made by the same layer that built it can
# land as an empty snapshot under BuildKit, and a copy by a separate command cannot.
#
# The build context is this directory:
#   docker build --build-arg BASE_IMAGE=docker.io/tuee22/hostbootstrap:basecontainer-cpu-amd64 .

ARG BASE_IMAGE
FROM ${BASE_IMAGE}

COPY cabal.project routed-fixture-service.cabal Main.hs /build/
WORKDIR /build
RUN ["cabal", "install", "--installdir=/opt/routed", "--install-method=copy", "--overwrite-policy=always", "exe:routed-fixture-service"]
RUN ["dd", "if=/opt/routed/routed-fixture-service", "of=/usr/local/bin/routed-fixture-service", "bs=4M", "status=none"]
RUN ["chmod", "0755", "/usr/local/bin/routed-fixture-service"]
RUN ["install", "-d", "-m", "0777", "/state"]
ENTRYPOINT ["/usr/local/bin/routed-fixture-service"]
