# LiteLLM gateway for Cloud Run: the same pinned image, config.yaml, keys.yaml and scripts as ../litellm-gateway,
# baked into the image (Cloud Run cannot bind-mount local files).
#
#   docker build -f docker/litellm.Dockerfile --build-context infra=docker ../litellm-gateway
#
# Only the files named below are copied: .env and .venv in the context are never read.
FROM ghcr.io/berriai/litellm:v1.112.1@sha256:2a7674629d3fe9307c7906a2d72488de6a875e27228fbe0332756753ec4d24b2

COPY config.yaml keys.yaml /etc/litellm/
COPY scripts/ /etc/litellm/scripts/
COPY --from=infra litellm-cloudrun.sh /etc/litellm/litellm-cloudrun.sh
# A Windows checkout (core.autocrlf) gives the scripts CRLF endings, which sh rejects: normalise them to LF.
# The base image runs as 65532 (non-root): switch to root only for this step, then back to the same user.
USER root
RUN sed -i 's/\r$//' /etc/litellm/litellm-cloudrun.sh /etc/litellm/scripts/*.sh
USER 65532:65532

ENTRYPOINT ["sh", "/etc/litellm/litellm-cloudrun.sh"]
