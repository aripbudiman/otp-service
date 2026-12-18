# otp-service

Layanan OTP sederhana berbasis Erlang/OTP. Image Docker dipublikasikan ke GitHub Container Registry (GHCR).

## Instalasi

Ganti `<username>` dengan username/org GitHub (huruf kecil semua).

### 1. Login ke GHCR (hanya jika package private)

Buat Personal Access Token (classic) dengan scope `read:packages`, lalu:

```bash
echo "<TOKEN>" | docker login ghcr.io -u <username> --password-stdin
```

Jika package public, langkah ini tidak perlu.

### 2a. Jalankan dengan Docker Compose (disarankan)

```bash
mkdir otp-service && cd otp-service
# salin docker-compose.yml dan .env.example dari repo ke folder ini
cp .env.example .env
```

Edit `.env`:

```env
API_KEY=<hasil: openssl rand -hex 32>   # wajib, minimal 16 karakter
IMAGE=ghcr.io/<username>/otp-service
IMAGE_TAG=latest
```

Jalankan:

```bash
docker compose pull
docker compose up -d
docker compose logs -f
```

### 2b. Jalankan dengan `docker run`

```bash
docker run -d --name otp-service --restart unless-stopped \
  -p 8080:8080 \
  -e API_KEY=<API_KEY_ANDA> \
  ghcr.io/<username>/otp-service:latest
```

### 2c. Build dari source

```bash
cp .env.example .env   # isi API_KEY
docker compose up -d --build
```

## Konfigurasi (environment)

| Variabel    | Default | Keterangan                                              |
|-------------|---------|---------------------------------------------------------|
| `API_KEY`   | -       | **Wajib**, minimal 16 karakter. Dikirim via header `x-api-key`. |
| `PORT`      | `8080`  | Port di dalam container.                                |
| `HOST_PORT` | `8080`  | Port yang dibuka di host (Compose).                     |
| `BIND`      | `0.0.0.0` | Alamat bind di dalam container.                       |
| `IMAGE`     | -       | Nama image GHCR (Compose).                              |
| `IMAGE_TAG` | `latest`| Tag image (Compose).                                    |

Jangan commit file `.env`.

## Pemakaian API

Semua request wajib memakai header `x-api-key`. Body boleh JSON atau form.

Minta kode (berlaku 5 menit, jeda 60 detik antar permintaan per key):

```bash
curl -X POST http://localhost:8080/otp/request \
  -H "x-api-key: $API_KEY" -H "Content-Type: application/json" \
  -d '{"key":"user@example.com"}'
# {"code":"123456","expires_in":300}
```

Verifikasi kode:

```bash
curl -X POST http://localhost:8080/otp/verify \
  -H "x-api-key: $API_KEY" -H "Content-Type: application/json" \
  -d '{"key":"user@example.com","code":"123456"}'
# {"valid":true}
```

Respons error: `401` API key salah, `400` request tidak valid, `422` kode salah/kedaluwarsa, `429` terlalu sering meminta (`retry_after` dalam detik).

## Update

```bash
docker compose pull && docker compose up -d
```

Untuk mengunci versi, set `IMAGE_TAG=1.0.0` (tersedia setelah push git tag `v1.0.0`).

## Publikasi ke GitHub Packages

Workflow [docker-publish.yml](.github/workflows/docker-publish.yml) mem-build dan mem-push image saat push ke `main`/`master` atau tag `v*.*.*`.

1. Push repo ke GitHub.
2. Settings → Actions → General → Workflow permissions → **Read and write**.
3. Untuk rilis versi: `git tag v1.0.0 && git push origin v1.0.0`.
4. Agar bisa di-pull tanpa login, ubah visibility package menjadi Public di halaman Packages.
