FROM node:22-trixie

ENV DEBIAN_FRONTEND=noninteractive

RUN apt-get update && apt-get install -y --no-install-recommends \
      ca-certificates \
      curl \
      dnsutils \
      iproute2 \
      iputils-ping \
      vim \
    && rm -rf /var/lib/apt/lists/*

RUN npm install -g @qwen-code/qwen-code@latest \
    && npm cache clean --force

ENTRYPOINT ["qwen"]
