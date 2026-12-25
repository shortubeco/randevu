import { defineConfig, loadEnv } from 'vite';
import react from '@vitejs/plugin-react';

// Geliştirmede /api istekleri çalışan API'ye yönlendirilir (varsayılan: yerel API, npm run start:dev).
// Canlı API ile denemek için API_PROXY ortam değişkenine https://randevu.hakanegne.xyz yazılır.
export default defineConfig(({ mode }) => ({
  plugins: [react()],
  server: {
    proxy: {
      '/api': {
        target: loadEnv(mode, '.', 'API_').API_PROXY ?? 'http://localhost:3000',
        changeOrigin: true,
      },
    },
  },
}));
