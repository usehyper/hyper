#include "applicationmanager.h"

#include <QFile>
#include <QSignalSpy>
#include <QTemporaryDir>
#include <QtTest>

class ApplicationManagerTest final : public QObject
{
    Q_OBJECT

private slots:
    void loadsAndSortsValidManifests();
    void rejectsInvalidManifestWithoutReplacingRegistry();
};

namespace {
void writeManifest(const QString &directory, const QString &name, const QByteArray &contents)
{
    QFile file(directory + QLatin1Char('/') + name);
    QVERIFY(file.open(QIODevice::WriteOnly));
    QCOMPARE(file.write(contents), contents.size());
}
}

void ApplicationManagerTest::loadsAndSortsValidManifests()
{
    QTemporaryDir directory;
    QVERIFY(directory.isValid());
    writeManifest(directory.path(), QStringLiteral("20-second.json"), R"({
        "id":"second","label":"Second","shortLabel":"2","program":"second-bin","order":20
    })");
    writeManifest(directory.path(), QStringLiteral("10-first.json"), R"({
        "id":"first","label":"First","shortLabel":"1","program":"first-bin","order":10,
        "waylandAppId":"org.hyper.First","arguments":["--safe"]
    })");
    qputenv("HYPER_SHELL_MANIFEST_DIR", directory.path().toUtf8());

    ApplicationManager manager;
    const auto applications = manager.applications();
    QCOMPARE(applications.size(), 2);
    QCOMPARE(applications.at(0).toMap().value("applicationId").toString(), QStringLiteral("first"));
    QCOMPARE(applications.at(1).toMap().value("applicationId").toString(), QStringLiteral("second"));
    QCOMPARE(applications.at(0).toMap().value("state").toString(), QStringLiteral("stopped"));
    QCOMPARE(manager.applicationIdForWaylandAppId(QStringLiteral("org.hyper.First")), QStringLiteral("first"));
    QVERIFY(manager.applicationIdForWaylandAppId(QStringLiteral("missing")).isEmpty());
}

void ApplicationManagerTest::rejectsInvalidManifestWithoutReplacingRegistry()
{
    QTemporaryDir validDirectory;
    QVERIFY(validDirectory.isValid());
    writeManifest(validDirectory.path(), QStringLiteral("valid.json"), R"({
        "id":"valid","label":"Valid","shortLabel":"V","program":"valid-bin"
    })");
    qputenv("HYPER_SHELL_MANIFEST_DIR", validDirectory.path().toUtf8());
    ApplicationManager manager;
    QCOMPARE(manager.applications().size(), 1);

    QTemporaryDir invalidDirectory;
    QVERIFY(invalidDirectory.isValid());
    writeManifest(invalidDirectory.path(), QStringLiteral("invalid.json"), R"({"id":"INVALID"})");
    qputenv("HYPER_SHELL_MANIFEST_DIR", invalidDirectory.path().toUtf8());
    QSignalSpy errors(&manager, &ApplicationManager::registryError);

    QVERIFY(!manager.reloadApplications());
    QVERIFY(!errors.isEmpty());
    QCOMPARE(manager.applications().size(), 1);
    QCOMPARE(manager.applications().at(0).toMap().value("applicationId").toString(), QStringLiteral("valid"));
}

QTEST_GUILESS_MAIN(ApplicationManagerTest)
#include "applicationmanager_test.moc"
