#include "crashguard.h"

namespace {
constexpr qint64 failureWindowMs = 60000;
constexpr qint64 cooldownMs = 30000;
constexpr qsizetype maximumFailures = 3;
}

void CrashGuard::recordFailure(const QString &applicationId, qint64 nowMs)
{
    auto &failures = m_failures[applicationId];
    failures.removeIf([nowMs](qint64 failure) {
        return failure < nowMs - failureWindowMs;
    });
    failures.append(nowMs);
    if (failures.size() >= maximumFailures) {
        m_blockedUntil.insert(applicationId, nowMs + cooldownMs);
        failures.clear();
    }
}

void CrashGuard::recordCleanExit(const QString &applicationId)
{
    m_failures.remove(applicationId);
    m_blockedUntil.remove(applicationId);
}

qint64 CrashGuard::remainingCooldownMs(const QString &applicationId, qint64 nowMs)
{
    const auto blockedUntil = m_blockedUntil.value(applicationId);
    if (blockedUntil <= nowMs) {
        m_blockedUntil.remove(applicationId);
        return 0;
    }
    return blockedUntil - nowMs;
}
