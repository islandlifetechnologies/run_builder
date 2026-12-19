import 'dart:convert';

import 'package:jaspr/server.dart' as js;
import 'package:run_builder/src/config/runner_type.dart';
import 'package:run_builder/src/engine/run_history.dart';
import 'package:run_builder/src/web/app.dart';
import 'package:test/test.dart';

void main() {
  test(
    'auto-expands error step in current run and keeps passing steps collapsed',
    () async {
      js.Jaspr.initializeApp();
      final now = DateTime(2026, 12, 17, 12);

      final rendered = await js.renderComponent(
        js.Document(
          body: RunBuilderApp(
            initialHistoryLimit: 5,
            initialLastChange: now,
            initialPackages: [
              PackageSnapshot(
                currentRunId: 1,
                name: 'pkg_a',
                path: '/ws/pkg_a',
                relativePath: 'pkg_a',
                runs: [
                  PackageRun(
                    failedStep: 'lint',
                    finishedAt: now,
                    id: 1,
                    startedAt: now,
                    status: PackageStatus.error,
                    steps: [
                      RunnerRun(
                        exitCode: 0,
                        finishedAt: now.add(const Duration(milliseconds: 1500)),
                        lines: [
                          LogLine(
                            stream: LogStream.stdout,
                            text: 'PASS_LINE_HIDDEN',
                            time: now,
                          ),
                        ],
                        runnerId: 'build',
                        runnerType: RunnerType.build,
                        startedAt: now,
                        status: StepStatus.success,
                      ),
                      RunnerRun(
                        exitCode: 1,
                        lines: [
                          LogLine(
                            stream: LogStream.stderr,
                            text: 'ERR_LINE_VISIBLE',
                            time: now,
                          ),
                        ],
                        runnerId: 'lint',
                        runnerType: RunnerType.lint,
                        status: StepStatus.error,
                      ),
                    ],
                    trigger: RunTrigger.startup,
                  ),
                ],
                status: PackageStatus.error,
              ),
            ],
            workspaceRoot: '/ws',
          ),
          title: 'run_builder',
        ),
      );

      final html = utf8.decode(rendered.body);
      expect(html, contains('ERR_LINE_VISIBLE'));
      expect(html, isNot(contains('PASS_LINE_HIDDEN')));
      expect(html, contains('1.5s'));
      expect(html, contains('History: 5'));
    },
  );
}
