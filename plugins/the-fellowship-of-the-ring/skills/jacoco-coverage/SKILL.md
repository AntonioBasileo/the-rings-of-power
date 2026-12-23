---
name: jacoco-coverage
description: Adds JaCoCo test coverage with a minimum threshold, chosen by the user, to a Maven or Gradle project. Reserved for the boromir agent of the fellowship; no one else can run it.
user-invocable: false
---

# JaCoCo test coverage

Only `the-fellowship-of-the-ring:boromir` can carry out this skill. If you are anyone else, stop here: do not follow these steps, and say that the request belongs to Boromir.

All your rules still apply, above all "Real databases" and "Adding to the build".

## 1. The user chooses the threshold

The minimum coverage percentage is decided by the user, and by no one else. So is what it measures: lines, branches or instructions.

- Use a value only when your task states it as the user's own choice: in the user's request, or as the user's answer passed on to you.
- Never propose, suggest, assume or default a value, not even as an example or as "the usual one". Do not derive it from the current coverage, from project files, from project knowledge or from what another agent thinks.
- A threshold already configured in the project is not the user's answer: report it and ask whether to keep it or which value to set.
- If the percentage or the measure is missing, do not edit the build file. End your work, as blocked, and ask for what is missing, without options for the percentage. In the same report list the additions that need Legolas's approval (step 3).

## 2. Read the project

- Find the build tool, the modules, the Java version, the existing test plugins and their settings, and any coverage configuration already there. Complete what is there instead of duplicating it.
- If the project is neither Maven nor Gradle, report it and stop.
- In a multi-module build, the user also chooses whether the minimum applies to each module or to the project as a whole: the two can give opposite results. Unless your task states it as the user's choice, do not edit the build file: end as blocked and ask, as in step 1.
- In a multi-module Maven build, the total needs a new module (step 4), which changes the structure of the project: the user has to agree. Ask together with the scope, in the same report: whether the minimum is per module or on the total and, for the total, whether you may add that module.

## 3. Get the addition approved

Request Legolas's approval as your rules say (see "Adding to the build"), then wait for it. List everything at once, because the requests you can make in a round are limited:

- Maven: `org.jacoco:jacoco-maven-plugin`, in the build plugins. Gradle: the built-in `jacoco` plugin and the JaCoCo tool version it downloads.
- Multi-module Maven build with a minimum on the total, or whose scope the user has not chosen yet: also `org.apache.maven.plugins:maven-resources-plugin`, in the new module, saying that it is needed only for the total.
- Use the version the project already manages, if any. Otherwise pick a release that supports the project's Java version, checked in an official source and not from memory.

## 4. Configure

Apply the rule to the `BUNDLE` element, the total of what is analysed: the project in a single-module build. In a multi-module build, apply it where the user chose (step 2): to each module with code, or to the total of all modules. The minimum is a ratio: the user's percentage divided by 100. The counter is `LINE`, `BRANCH` or `INSTRUCTION`, as the user chose.

Do not exclude classes or packages, unless the user asked for it.

**Maven**

- `prepare-agent`, then `report` and `check` bound to `verify`.
- If Surefire or Failsafe already set `argLine`, keep their options and add `@{argLine}`, otherwise the agent is not attached.
- If integration tests run with Failsafe, count them too: `prepare-agent-integration`, `merge` of the two execution files, and `report` and `check` on the merged file.
- In a multi-module build, `check` verifies the classes of one module at a time, and `report-aggregate` only writes a report. For a minimum on each module, bind `check` in every module with code.
- For a minimum on the total, do not check each module. It takes a module used only for this, added only if the user agreed (step 2):
  - give it `pom` packaging and a dependency on every module with code, so that it is built after them, and skip its installation and deployment;
  - in `prepare-package`, copy the compiled classes of every module into its own output directory with `maven-resources-plugin` (`copy-resources`);
  - in `verify`, `merge` the execution files of all modules, then run `report` and `check` on the merged file. The report of the total is the one in this module: it covers the classes of all modules, without their source lines;
  - two classes with the same full name in different modules would overwrite each other: look for them, and report them as blocked.

**Gradle**

- `jacocoTestReport` after the tests, and `jacocoTestCoverageVerification` with the rule.
- Make `check` depend on `jacocoTestCoverageVerification`: it does not by default.
- If there are other test tasks, such as integration tests, include their execution data in the report and in the verification.
- In a multi-module build, for the total use one `JacocoCoverageVerification` task with the classes and the execution data of all modules; for each module, one rule in every module.

## 5. Verify

- Before running anything, check which database the tests would reach, as your rules say.
- Run the full build with the wrapper (`./mvnw verify`, `./gradlew build`).
- Check that the report was generated and that the check really ran: JaCoCo skips it, without failing, when there is no execution data, for example with `-DskipTests`.
- With a minimum on each module, a module with code but no tests has no execution data: its check is skipped and the build passes with no coverage at all. Name every such module in your report: the minimum is not enforced on it.
- If coverage is below the threshold, the build fails as intended. Do not lower the threshold, exclude code or write hollow tests to get past it: report the current coverage and the least covered classes, and ask the user how to proceed.

## 6. Report

State the threshold, the measure and, in a multi-module build, the scope the user chose, the changes to the build file, the measured coverage, where the report is, and what you could not verify.
