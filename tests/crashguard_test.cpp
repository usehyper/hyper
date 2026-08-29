#include "crashguard.h"

#include <QtTest>

class CrashGuardTest final : public QObject
{
    Q_OBJECT

private slots:
    void blocksAfterThreeRecentFailures();
    void ignoresFailuresOutsideWindow();
    void cleanExitResetsPolicy();
};

void CrashGuardTest::blocksAfterThreeRecentFailures()
{
    CrashGuard guard;
    guard.recordFailure(QStringLiteral("terminal"), 1000);
    guard.recordFailure(QStringLiteral("terminal"), 2000);
    QCOMPARE(guard.remainingCooldownMs(QStringLiteral("terminal"), 2500), 0);
    guard.recordFailure(QStringLiteral("terminal"), 3000);
    QCOMPARE(guard.remainingCooldownMs(QStringLiteral("terminal"), 3000), 30000);
    QCOMPARE(guard.remainingCooldownMs(QStringLiteral("terminal"), 33000), 0);
}

void CrashGuardTest::ignoresFailuresOutsideWindow()
{
    CrashGuard guard;
    guard.recordFailure(QStringLiteral("terminal"), 1000);
    guard.recordFailure(QStringLiteral("terminal"), 2000);
    guard.recordFailure(QStringLiteral("terminal"), 63000);
    QCOMPARE(guard.remainingCooldownMs(QStringLiteral("terminal"), 63000), 0);
}

void CrashGuardTest::cleanExitResetsPolicy()
{
    CrashGuard guard;
    guard.recordFailure(QStringLiteral("terminal"), 1000);
    guard.recordFailure(QStringLiteral("terminal"), 2000);
    guard.recordCleanExit(QStringLiteral("terminal"));
    guard.recordFailure(QStringLiteral("terminal"), 3000);
    QCOMPARE(guard.remainingCooldownMs(QStringLiteral("terminal"), 3000), 0);
}

QTEST_GUILESS_MAIN(CrashGuardTest)
#include "crashguard_test.moc"
