#!/usr/bin/env bash
# One command for GitHub Codespaces: install, build, start.  Usage: bash cloud.sh
set -euo pipefail
cd "$(dirname "$0")"
PDF=backend/data/raw/these_vagues_froid.pdf
PDF_URL=https://theses.hal.science/tel-05150019v1/file/144944_CADIOU_2025_archivage.pdf

if [ ! -f backend/.env ]; then
  cp backend/.env.example backend/.env
  echo "Created backend/.env. Fill NEO4J_URI, NEO4J_USER, NEO4J_PASSWORD, then run again."
  exit 0
fi

if [ "$(head -c 4 "$PDF" 2>/dev/null || true)" != "%PDF" ]; then
  curl -fL -o "$PDF" "$PDF_URL" || true
  if [ "$(head -c 4 "$PDF" 2>/dev/null || true)" != "%PDF" ]; then
    rm -f "$PDF"
    echo "Automatic download failed. Open this link in your browser:"
    echo "  $PDF_URL"
    echo "Upload the file into backend/data/raw/ as these_vagues_froid.pdf, then run again."
    exit 1
  fi
fi

[ -d .venv ] || python3 -m venv .venv
source .venv/bin/activate
pip install -q torch --index-url https://download.pytorch.org/whl/cpu
pip install -q -r backend/requirements.txt

if [ ! -f .venv/build_done ]; then
  python backend/scripts/01_ingest_pdf.py
  python backend/scripts/fast_build_mvp.py --force
  touch .venv/build_done
fi

# Cloud-only Vite config: the browser reaches the API through the same address.
cat > frontend/vite.cloud.config.js <<'CFG'
import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'

export default defineConfig({
  plugins: [react()],
  server: {
    host: '127.0.0.1',
    port: 5173,
    allowedHosts: ['.app.github.dev'],
    proxy: {
      '/api': {
        target: 'http://127.0.0.1:8000',
        rewrite: (path) => path.replace(/^\/api/, ''),
      },
    },
  },
})
CFG

(cd frontend && npm install --no-audit --no-fund)
python -m uvicorn backend.app.main:app --host 127.0.0.1 --port 8000 &
trap "kill $!" EXIT
cd frontend
VITE_API_URL=/api npx vite --config vite.cloud.config.js
