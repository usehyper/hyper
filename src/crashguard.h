#pragma once

#include <QHash>
#include <QList>
#include <QString>

class CrashGuard final
{
public:
    void recordFailure(const QString &applicationId, qint64 nowMs);
    void recordCleanExit(const QString &applicationId);
    qint64 remainingCooldownMs(const QString &applicationId, qint64 nowMs);

private:
    QHash<QString, QList<qint64>> m_failures;
    QHash<QString, qint64> m_blockedUntil;
};
