#pragma once

#include "crashguard.h"

#include <QHash>
#include <QObject>
#include <QPointer>
#include <QProcess>
#include <QProcessEnvironment>
#include <QSet>
#include <QString>
#include <QTimer>
#include <QVariantList>
#include <QVariantMap>

class ApplicationManager final : public QObject
{
    Q_OBJECT
    Q_PROPERTY(QVariantList applications READ applications NOTIFY applicationsChanged)

public:
    explicit ApplicationManager(QObject *parent = nullptr);

    QVariantList applications() const;

    Q_INVOKABLE bool launch(const QString &applicationId);
    Q_INVOKABLE bool terminate(const QString &applicationId);
    Q_INVOKABLE bool isRunning(const QString &applicationId) const;
    Q_INVOKABLE bool reloadApplications();
    Q_INVOKABLE QString applicationIdForWaylandAppId(const QString &waylandAppId) const;
    Q_INVOKABLE QString applicationIdForProcessId(qint64 processId) const;
    Q_INVOKABLE QString registerSurface(qint64 processId);
    Q_INVOKABLE void markSurfaceReady(const QString &applicationId);

signals:
    void applicationsChanged();
    void registryError(const QString &path, const QString &reason);
    void launchFailed(const QString &applicationId, const QString &reason);
    void applicationLaunched(const QString &applicationId);
    void applicationExited(const QString &applicationId, int exitCode);
    void applicationCrashed(const QString &applicationId, int exitCode);
    void applicationStateChanged(const QString &applicationId, bool running);
    void activationRequested(const QString &applicationId);

private:
    QProcessEnvironment childEnvironment() const;
    QStringList manifestDirectories() const;
    bool loadManifest(const QString &path, QHash<QString, QVariantMap> &definitions);
    void clearProcess(const QString &applicationId, QProcess *process, int exitCode);
    bool stopScope(const QString &applicationId);

    QHash<QString, QVariantMap> m_definitions;
    QHash<QString, QPointer<QProcess>> m_processes;
    QHash<QString, QString> m_scopeNames;
    QHash<QString, QPointer<QTimer>> m_startupTimers;
    QSet<QString> m_readyApplications;
    CrashGuard m_crashGuard;
};
