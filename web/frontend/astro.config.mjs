import node from '@astrojs/node';
import tailwindcss from '@tailwindcss/vite';
import { defineConfig } from 'astro/config';

export default defineConfig({
  // Rendered on the server, so that a page can call the backend by its name inside the Docker network.
  output: 'server',
  adapter: node({ mode: 'standalone' }),
  server: { host: true, port: 4321 },
  vite: {
    plugins: [tailwindcss()],
    server: {
      // File-change events do not always cross a Docker Desktop bind mount: docker-compose.yml turns polling on.
      watch: { usePolling: process.env.WATCH_POLLING === 'true' },
    },
  },
});
