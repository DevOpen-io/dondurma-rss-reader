# Teknik sağlamlaştırma (2026-12)

[Belge dizini](../README.md)

`feat/technical-hardening` branch'inde (taban `main` @ `36636e6`, sürüm `1.8.0+23`) yapılan denetim, düzeltme ve ölçümlerin kaydı. Branch yerel; merge, tag, sürüm artışı ya da store gönderimi yapılmadı.

| Belge | İçerik |
|---|---|
| [FINAL-REPORT.md](FINAL-REPORT.md) | Özet, sayılar, karar |
| [BASELINE.md](BASELINE.md) | Başlangıç ortamı ve kalite kapıları |
| [FINDINGS.md](FINDINGS.md) | Tüm bulgular (TH-xxx), durum, test, commit |
| [IMPLEMENTATION.md](IMPLEMENTATION.md) | Commit başına değişiklik, gerekçe, geri alma |
| [ARCHITECTURE-AUDIT.md](ARCHITECTURE-AUDIT.md) | Harita, doküman/kod çelişkileri, FeedProvider |
| [STORAGE-ANALYSIS.md](STORAGE-ANALYSIS.md) | Maliyet modeli, ölçümler, alternatifler |
| [SYNC-READINESS.md](SYNC-READINESS.md) | Yedek güvenilirliği, tam yedek fizibilitesi, sync |
| [SECURITY-AUDIT.md](SECURITY-AUDIT.md) | Güvenlik bulguları ve güvenli bulunanlar |
| [PLATFORM-MATRIX.md](PLATFORM-MATRIX.md) | Platform başına doğrulama, eksik özellik fizibilitesi |
| [CI-RELEASE-ANALYSIS.md](CI-RELEASE-ANALYSIS.md) | Android lint kök nedeni, preflight, CI |
| [PERFORMANCE-REPORT.md](PERFORMANCE-REPORT.md) | Yöntem, gürültü analizi, önce/sonra |
| [TEST-REPORT.md](TEST-REPORT.md) | Test sayıları, kapsam, flaky kontrolü, atlananlar |
| [REMAINING-RISKS.md](REMAINING-RISKS.md) | Açık riskler, öncelikli öneriler, ölçülemeyenler |
| [benchmarks/](benchmarks/) | Ham benchmark JSON/CSV |
| [appendix/](appendix/) | Alt denetimlerin ham (İngilizce) notları |

Benchmark'ları yeniden koşmak için: `tool/benchmarks/run.sh <çıktı.json>` (host VM, JIT; cihaz performansı değildir).
