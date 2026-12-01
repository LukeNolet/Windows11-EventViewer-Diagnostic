import { defineConfig } from 'vite';
import react from '@vitejs/plugin-react';
import tailwindcss from '@tailwindcss/vite';

export default defineConfig({
  plugins: [react(), tailwindcss()],
  // Serve docs/ (the guide PDF) at the site root so there is only one copy of it
  publicDir: 'docs',
  server: {
    port: 3000,
    host: '0.0.0.0',
    hmr: false,
  },
});
