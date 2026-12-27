# ============================================================
# Image MinIO (kho ảnh sản phẩm) dựng từ mã nguồn chính thức của MinIO.
# Lý do: Docker Hub không còn image minio/minio nên máy mới không tải được.
# Máy đã có sẵn image minio/minio thì KHÔNG cần dựng lại.
#
#   docker build -t minio/minio minio/        # tải ~250MB, vài phút, cần ~2GB RAM trống
#
# Phiên bản: RELEASE.2025-10-15T17-29-55Z (bản phát hành cuối của mã nguồn mở), ghim theo
# commit 9e49d5e7a648; lệnh `go` tự đối chiếu checksum với sum.golang.org.
# ============================================================
FROM golang:1.27-alpine AS build
ENV CGO_ENABLED=0
# -p 2: biên dịch tối đa 2 gói cùng lúc để không hết RAM trên máy yếu.
RUN go install -p 2 -trimpath -ldflags "-s -w" github.com/minio/minio@v0.0.0-20251015172955-9e49d5e7a648

FROM alpine:3
LABEL org.opencontainers.image.source="https://github.com/minio/minio" \
      org.opencontainers.image.version="RELEASE.2025-10-15T17-29-55Z" \
      org.opencontainers.image.licenses="AGPL-3.0"
COPY --from=build /go/bin/minio /usr/bin/minio
EXPOSE 9000 9001
ENTRYPOINT ["minio"]
