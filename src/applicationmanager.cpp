#include "applicationmanager.h"

#include <QCoreApplication>
#include <QDateTime>
#include <QDir>
#include <QFile>
#include <QFileInfo>
#include <QJsonArray>
#include <QJsonDocument>
#include <QJsonObject>
#include <QRegularExpression>
#include <algorithm>

namespace {
constexpr auto manifestEnvironmentVariable = "HYPER_SHELL_MANIFEST_DIR";

QStringList jsonStringList(const QJsonValue &value)
{
    QStringList result;
    for (const auto entry : value.toArray()) {
        if (!entry.isString()) {
            return {};
        }
        result.append(entry.toString());
    }
    return result;
}
}

ApplicationManager::ApplicationManager(QObject *parent)
    : QObject(parent)
{
    reloadApplications();
}

QVariantList ApplicationManager::applications() const
{
    QVariantList result;
    result.reserve(m_definitions.size());
    for (auto iterator = m_definitions.cbegin(); iterator != m_definitions.cend(); ++iterator) {
        auto application = iterator.value();
        application.insert(QStringLiteral("running"), isRunning(iterator.key()));
        application.insert(QStringLiteral("state"), !isRunning(iterator.key())
            ? QStringLiteral("stopped")
            : (m_readyApplications.contains(iterator.key())
                ? QStringLiteral("running") : QStringLiteral("starting")));
        result.append(application);
    }
    std::sort(result.begin(), result.end(), [](const QVariant &left, const QVariant &right) {
        return left.toMap().value(QStringLiteral("order")).toInt()
            < right.toMap().value(QStringLiteral("order")).toInt();
    });
    return result;
}

QProcessEnvironment ApplicationManager::childEnvironment() const
{
    auto environment = QProcessEnvironment::systemEnvironment();
    auto waylandDisplay = qEnvironmentVariable("HYPER_APP_WAYLAND_DISPLAY");
    if (waylandDisplay.isEmpty()) {
        waylandDisplay = environment.value(QStringLiteral("WAYLAND_DISPLAY"));
    }
    if (waylandDisplay.isEmpty()) {
        waylandDisplay = QStringLiteral("wayland-hyper");
    }
    environment.insert(QStringLiteral("WAYLAND_DISPLAY"), waylandDisplay);
    environment.insert(QStringLiteral("QT_QPA_PLATFORM"), QStringLiteral("wayland"));
    environment.insert(QStringLiteral("GDK_BACKEND"), QStringLiteral("wayland"));
    return environment;
}

QStringList ApplicationManager::manifestDirectories() const
{
    QStringList directories;
    const auto configuredDirectory = qEnvironmentVariable(manifestEnvironmentVariable);
    if (!configuredDirectory.isEmpty()) {
        directories.append(configuredDirectory);
    }
    directories.append(QStringLiteral("/usr/share/hyper-shell/applications"));
    directories.append(QDir(QCoreApplication::applicationDirPath())
                           .absoluteFilePath(QStringLiteral("../share/hyper-shell/applications")));
    directories.append(QDir(QCoreApplication::applicationDirPath())
                           .absoluteFilePath(QStringLiteral("../applications")));
    return directories;
}

bool ApplicationManager::reloadApplications()
{
    QHash<QString, QVariantMap> definitions;
    for (const auto &directoryPath : manifestDirectories()) {
        QDir directory(directoryPath);
        if (!directory.exists()) {
            continue;
        }
        const auto manifests = directory.entryInfoList({QStringLiteral("*.json")}, QDir::Files, QDir::Name);
        for (const auto &manifest : manifests) {
            loadManifest(manifest.absoluteFilePath(), definitions);
        }
        // The first existing registry is authoritative. Falling through after
        // malformed manifests could silently launch applications from another
        // installation or the development tree.
        break;
    }
    if (definitions.isEmpty()) {
        emit registryError(QString(), QStringLiteral("No valid application manifests were found"));
        return false;
    }
    m_definitions = std::move(definitions);
    emit applicationsChanged();
    return true;
}

bool ApplicationManager::loadManifest(const QString &path, QHash<QString, QVariantMap> &definitions)
{
    const QFileInfo fileInfo(path);
    if (!fileInfo.isFile() || fileInfo.isSymLink()) {
        emit registryError(path, QStringLiteral("Manifest must be a regular file"));
        return false;
    }

    QFile file(path);
    if (!file.open(QIODevice::ReadOnly)) {
        emit registryError(path, file.errorString());
        return false;
    }

    QJsonParseError parseError;
    const auto document = QJsonDocument::fromJson(file.readAll(), &parseError);
    if (parseError.error != QJsonParseError::NoError || !document.isObject()) {
        emit registryError(path, QStringLiteral("Invalid JSON: %1").arg(parseError.errorString()));
        return false;
    }

    const auto object = document.object();
    const auto id = object.value(QStringLiteral("id")).toString();
    const auto label = object.value(QStringLiteral("label")).toString();
    const auto shortLabel = object.value(QStringLiteral("shortLabel")).toString();
    const auto program = object.value(QStringLiteral("program")).toString();
    static const QRegularExpression validId(QStringLiteral("^[a-z][a-z0-9-]{1,31}$"));

    if (!validId.match(id).hasMatch() || label.isEmpty() || shortLabel.isEmpty() || program.isEmpty()) {
        emit registryError(path, QStringLiteral("Required id, label, shortLabel, or program is invalid"));
        return false;
    }
    if (definitions.contains(id)) {
        emit registryError(path, QStringLiteral("Duplicate application id: %1").arg(id));
        return false;
    }

    const auto argumentsValue = object.value(QStringLiteral("arguments"));
    if (!argumentsValue.isUndefined() && !argumentsValue.isArray()) {
        emit registryError(path, QStringLiteral("arguments must be an array of strings"));
        return false;
    }
    const auto arguments = jsonStringList(argumentsValue);
    if (arguments.size() != argumentsValue.toArray().size()) {
        emit registryError(path, QStringLiteral("arguments must contain only strings"));
        return false;
    }

    QVariantMap definition;
    definition.insert(QStringLiteral("applicationId"), id);
    definition.insert(QStringLiteral("label"), label);
    definition.insert(QStringLiteral("shortLabel"), shortLabel.left(8));
    definition.insert(QStringLiteral("program"), program);
    definition.insert(QStringLiteral("arguments"), arguments);
    definition.insert(QStringLiteral("waylandAppId"), object.value(QStringLiteral("waylandAppId")).toString());
    definition.insert(QStringLiteral("order"), object.value(QStringLiteral("order")).toInt(100));
    definition.insert(QStringLiteral("memoryHigh"), object.value(QStringLiteral("memoryHigh")).toString(QStringLiteral("4G")));
    definition.insert(QStringLiteral("tasksMax"), object.value(QStringLiteral("tasksMax")).toInt(512));
    const auto startupTimeoutMs = object.value(QStringLiteral("startupTimeoutMs")).toInt(20000);
    if (startupTimeoutMs < 1000 || startupTimeoutMs > 120000) {
        emit registryError(path, QStringLiteral("startupTimeoutMs must be between 1000 and 120000"));
        return false;
    }
    definition.insert(QStringLiteral("startupTimeoutMs"), startupTimeoutMs);
    definitions.insert(id, definition);
    return true;
}

bool ApplicationManager::launch(const QString &applicationId)
{
    const auto definition = m_definitions.constFind(applicationId);
    if (definition == m_definitions.cend()) {
        emit launchFailed(applicationId, QStringLiteral("Application is not registered"));
        return false;
    }
    if (isRunning(applicationId)) {
        emit activationRequested(applicationId);
        return true;
    }
    const auto cooldownMs = m_crashGuard.remainingCooldownMs(
        applicationId, QDateTime::currentMSecsSinceEpoch());
    if (cooldownMs > 0) {
        emit launchFailed(applicationId, QStringLiteral("Application is temporarily blocked after repeated failures (%1 seconds remaining)")
            .arg((cooldownMs + 999) / 1000));
        return false;
    }

    const auto scopeName = QStringLiteral("hyper-app-%1-%2")
                               .arg(applicationId)
                               .arg(QDateTime::currentMSecsSinceEpoch());
    QStringList arguments = {
        QStringLiteral("--user"), QStringLiteral("--scope"), QStringLiteral("--quiet"),
        QStringLiteral("--collect"), QStringLiteral("--unit=%1").arg(scopeName),
        QStringLiteral("--property=MemoryAccounting=yes"),
        QStringLiteral("--property=MemoryHigh=%1").arg(definition->value(QStringLiteral("memoryHigh")).toString()),
        QStringLiteral("--property=TasksMax=%1").arg(definition->value(QStringLiteral("tasksMax")).toInt()),
        QStringLiteral("--"), definition->value(QStringLiteral("program")).toString(),
    };
    arguments.append(definition->value(QStringLiteral("arguments")).toStringList());

    auto *process = new QProcess(this);
    process->setProcessEnvironment(childEnvironment());
    process->setProgram(QStringLiteral("systemd-run"));
    process->setArguments(arguments);
    process->setProcessChannelMode(QProcess::ForwardedChannels);
    connect(process, &QProcess::errorOccurred, this,
            [this, applicationId, process](QProcess::ProcessError error) {
                if (error == QProcess::FailedToStart) {
                    emit launchFailed(applicationId, process->errorString());
                    clearProcess(applicationId, process, -1);
                }
            });
    connect(process, qOverload<int, QProcess::ExitStatus>(&QProcess::finished), this,
            [this, applicationId, process](int exitCode, QProcess::ExitStatus) {
                clearProcess(applicationId, process, exitCode);
            });

    m_processes.insert(applicationId, process);
    m_scopeNames.insert(applicationId, scopeName);
    process->start();
    if (!process->waitForStarted(3000)) {
        emit launchFailed(applicationId, QStringLiteral("Unable to start supervised application scope"));
        clearProcess(applicationId, process, -1);
        return false;
    }
    emit applicationLaunched(applicationId);
    emit applicationStateChanged(applicationId, true);
    emit applicationsChanged();

    auto *startupTimer = new QTimer(this);
    startupTimer->setSingleShot(true);
    connect(startupTimer, &QTimer::timeout, this, [this, applicationId] {
        if (!m_readyApplications.contains(applicationId) && isRunning(applicationId)) {
            emit launchFailed(applicationId, QStringLiteral("Application did not present a Wayland surface before the startup deadline"));
            stopScope(applicationId);
        }
    });
    m_startupTimers.insert(applicationId, startupTimer);
    startupTimer->start(definition->value(QStringLiteral("startupTimeoutMs")).toInt());
    return true;
}

bool ApplicationManager::terminate(const QString &applicationId)
{
    return stopScope(applicationId);
}

bool ApplicationManager::isRunning(const QString &applicationId) const
{
    const auto process = m_processes.value(applicationId);
    return process && process->state() != QProcess::NotRunning;
}

void ApplicationManager::clearProcess(const QString &applicationId, QProcess *process, int exitCode)
{
    if (m_processes.value(applicationId) != process) {
        return;
    }
    m_processes.remove(applicationId);
    m_scopeNames.remove(applicationId);
    const bool wasReady = m_readyApplications.remove(applicationId);
    if (const auto timer = m_startupTimers.take(applicationId)) {
        timer->stop();
        timer->deleteLater();
    }
    if (wasReady && exitCode != 0) {
        m_crashGuard.recordFailure(applicationId, QDateTime::currentMSecsSinceEpoch());
        emit applicationCrashed(applicationId, exitCode);
    } else if (!wasReady && exitCode != 0) {
        m_crashGuard.recordFailure(applicationId, QDateTime::currentMSecsSinceEpoch());
        emit launchFailed(applicationId, QStringLiteral("Application exited before presenting a Wayland surface"));
    } else if (exitCode == 0) {
        m_crashGuard.recordCleanExit(applicationId);
    }
    emit applicationExited(applicationId, exitCode);
    emit applicationStateChanged(applicationId, false);
    emit applicationsChanged();
    process->deleteLater();
}

bool ApplicationManager::stopScope(const QString &applicationId)
{
    const auto scopeName = m_scopeNames.value(applicationId);
    if (scopeName.isEmpty() || !isRunning(applicationId)) {
        return false;
    }
    return QProcess::startDetached(QStringLiteral("systemctl"), {
        QStringLiteral("--user"), QStringLiteral("stop"), scopeName + QStringLiteral(".scope")
    });
}

QString ApplicationManager::applicationIdForWaylandAppId(const QString &waylandAppId) const
{
    if (waylandAppId.isEmpty()) {
        return {};
    }
    for (auto iterator = m_definitions.cbegin(); iterator != m_definitions.cend(); ++iterator) {
        if (iterator.value().value(QStringLiteral("waylandAppId")).toString() == waylandAppId) {
            return iterator.key();
        }
    }
    return {};
}

QString ApplicationManager::applicationIdForProcessId(qint64 processId) const
{
    if (processId <= 0) {
        return {};
    }

    QFile cgroupFile(QStringLiteral("/proc/%1/cgroup").arg(processId));
    if (!cgroupFile.open(QIODevice::ReadOnly | QIODevice::Text)) {
        return {};
    }
    const auto cgroup = QString::fromUtf8(cgroupFile.readAll());
    for (auto iterator = m_scopeNames.cbegin(); iterator != m_scopeNames.cend(); ++iterator) {
        if (cgroup.contains(QLatin1Char('/') + iterator.value() + QStringLiteral(".scope"))) {
            return iterator.key();
        }
    }
    return {};
}

QString ApplicationManager::registerSurface(qint64 processId)
{
    const auto applicationId = applicationIdForProcessId(processId);
    if (applicationId.isEmpty()) {
        return {};
    }
    markSurfaceReady(applicationId);
    return applicationId;
}

void ApplicationManager::markSurfaceReady(const QString &applicationId)
{
    if (!m_definitions.contains(applicationId) || !isRunning(applicationId)) {
        return;
    }
    if (const auto timer = m_startupTimers.take(applicationId)) {
        timer->stop();
        timer->deleteLater();
    }
    if (!m_readyApplications.contains(applicationId)) {
        m_readyApplications.insert(applicationId);
        emit applicationsChanged();
    }
}
