# syntax=docker/dockerfile:1
# The Maryam frontend in development mode. The image holds only Node.js and the entrypoint: the source is mounted
# from the repository and the packages live in a named volume (see docker-compose.yml), so neither needs a rebuild.
FROM node:24-slim

# The volume mounted on /app/node_modules inherits the owner of this directory, so the unprivileged user can fill it.
RUN mkdir -p /app/node_modules && chown -R node:node /app
WORKDIR /app

COPY docker-entrypoint.sh /usr/local/bin/docker-entrypoint.sh
# A script saved with Windows line endings would fail in the container: strip any CR.
RUN sed -i 's/\r$//' /usr/local/bin/docker-entrypoint.sh && chmod +x /usr/local/bin/docker-entrypoint.sh

USER node
EXPOSE 4321
ENTRYPOINT ["docker-entrypoint.sh"]
CMD ["npm", "run", "dev"]
