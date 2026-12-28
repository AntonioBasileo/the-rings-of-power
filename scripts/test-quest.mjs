// Tests of plugins/the-fellowship-of-the-ring/workflows/quest.js with stand-in agents:
// which developers work, in which order, what each agent is told and what the quest returns.
// Run it from anywhere with: node --test scripts/test-quest.mjs
import assert from 'node:assert/strict'
import { readFileSync } from 'node:fs'
import { test } from 'node:test'

const source = readFileSync(new URL('../plugins/the-fellowship-of-the-ring/workflows/quest.js', import.meta.url), 'utf8')
const AsyncFunction = Object.getPrototypeOf(async () => {}).constructor
const script = new AsyncFunction('args', 'agent', 'phase', 'log', source.replace('export const meta', 'const meta'))

const PREFIX = 'the-fellowship-of-the-ring:'
const knowledge = { knowledgeForBilbo: [], outdatedKnowledge: [] }
const developed = (summary, extra = {}) =>
  ({ status: 'done', filesChanged: [`${summary}.txt`], summary, openQuestions: [], additions: [], buildChanges: [], ...knowledge, ...extra })
const tested = (extra = {}) =>
  ({ status: 'passed', filesChanged: [], summary: 'tests', commandsRun: [], defects: [], additions: [], buildChanges: [], ...knowledge, ...extra })
const reviewed = (extra = {}) =>
  ({ status: 'approved', summary: 'review', blockingFindings: [], otherFindings: [], checksNotRun: [], ...knowledge, ...extra })
const defects = (problem) => tested({ status: 'defects_found', defects: [problem] })

// Runs the quest. "replies" has, for each agent, its reports in order: the last one is
// repeated. An agent without replies passes.
async function quest(args, replies = {}) {
  const calls = []
  const defaults = { boromir: [tested()], legolas: [reviewed()] }
  const agent = async (task, { agentType }) => {
    assert.ok(agentType.startsWith(PREFIX), agentType)
    const name = agentType.slice(PREFIX.length)
    const count = calls.filter((call) => call.name === name).length
    calls.push({ name, task })
    const list = replies[name] ?? defaults[name] ?? [developed(`work of ${name}`)]
    return structuredClone(list[Math.min(count, list.length - 1)])
  }
  const result = await script(args, agent, () => {}, () => {})
  const tasks = (name) => calls.filter((call) => call.name === name).map((call) => call.task)
  return { result, order: calls.map((call) => call.name), tasks }
}

const request = 'add the orders screen'
const java = { request, developers: 'aragorn' }
const both = { request, developers: ['celeborn', 'galadriel'] }

test('Aragorn works when he is named, and is told of no one else', async () => {
  const { result, order, tasks } = await quest(java)
  assert.equal(result.status, 'approved')
  assert.deepEqual(order, ['aragorn', 'boromir', 'legolas'])
  assert.doesNotMatch(tasks('aragorn')[0], /developers of this request/)
  assert.match(tasks('boromir')[0], /^Aragorn finished this change:\nAragorn:\n> work of aragorn/m)
  assert.equal(result.development.summary, 'work of aragorn')
})

test('there is no default developer', async () => {
  for (const args of [request, { request }, { request, developers: null }]) {
    let started = 0
    const agent = async () => { started++ }
    await assert.rejects(script(args, agent, () => {}, () => {}), /"developers" in args/, JSON.stringify(args))
    assert.equal(started, 0)
  }
})

test('one developer can be named, as a text or a list, also twice', async () => {
  for (const developers of ['celeborn', ['celeborn'], ['celeborn', 'celeborn']]) {
    const { order, tasks } = await quest({ request, developers })
    assert.deepEqual(order, ['celeborn', 'boromir', 'legolas'])
    assert.doesNotMatch(tasks('celeborn')[0], /developers of this request/)
    assert.match(tasks('boromir')[0], /^Celeborn finished this change:\nCeleborn:\n> work of celeborn/m)
  }
})

test('anything but a developer is refused before an agent starts', async () => {
  for (const developers of [[], '', ['gandalf'], 'boromir', ['celeborn', 'sauron'], 'Celeborn', 'toString', '__proto__', [1], '["celeborn"]']) {
    let started = 0
    const agent = async () => { started++ }
    await assert.rejects(script({ request, developers }, agent, () => {}, () => {}), /"developers" in args/, JSON.stringify(developers))
    assert.equal(started, 0)
  }
})

test('several developers work one after the other, in the given order', async () => {
  const { result, order, tasks } = await quest(both)
  assert.deepEqual(order, ['celeborn', 'galadriel', 'boromir', 'legolas'])
  assert.match(tasks('celeborn')[0], /Celeborn and Galadriel\. You are Celeborn\./)
  assert.doesNotMatch(tasks('celeborn')[0], /work of celeborn/)
  assert.match(tasks('galadriel')[0], /You are Galadriel\./)
  assert.match(tasks('galadriel')[0], /Celeborn(, round 1)?:\s*> work of celeborn/)
  assert.match(tasks('boromir')[0], /^Celeborn and Galadriel finished this change:/m)
  assert.match(tasks('legolas')[0], /work of celeborn[\s\S]*work of galadriel/)
  assert.deepEqual(result.history.slice(0, 2).map((entry) => entry.agent), ['celeborn', 'galadriel'])
})

test('their reports are merged', async () => {
  const { result } = await quest(both, {
    celeborn: [developed('api', { filesChanged: ['api.py', 'shared.json'], openQuestions: ['q1'] })],
    galadriel: [developed('screen', { status: 'no_changes', filesChanged: ['shared.json'], openQuestions: ['q2'] })],
  })
  assert.deepEqual(result.development, {
    status: 'done',
    filesChanged: ['api.py', 'shared.json'],
    summary: 'Celeborn: api\nGaladriel: screen',
    openQuestions: ['q1', 'q2'],
  })
  assert.deepEqual(result.filesChanged, ['api.py', 'shared.json'])
})

test('the quest ends without checks only if every developer changed nothing', async () => {
  const nothing = developed('nothing', { status: 'no_changes', filesChanged: [] })
  const { result, order } = await quest(both, { celeborn: [nothing], galadriel: [nothing] })
  assert.equal(result.status, 'no_changes')
  assert.deepEqual(order, ['celeborn', 'galadriel'])
  for (const replies of [{ celeborn: [nothing] }, { galadriel: [nothing] }]) {
    assert.deepEqual((await quest(both, replies)).order, ['celeborn', 'galadriel', 'boromir', 'legolas'])
  }
})

test('a blocked or failed developer ends the quest and keeps the work done before', async () => {
  const blocked = developed('cannot', { status: 'blocked', filesChanged: [] })
  const first = await quest(both, { celeborn: [blocked] })
  assert.equal(first.result.status, 'blocked')
  assert.deepEqual(first.order, ['celeborn'])

  const second = await quest(both, { galadriel: [blocked] })
  assert.equal(second.result.status, 'blocked')
  assert.deepEqual(second.order, ['celeborn', 'galadriel'])
  assert.equal(second.result.development.status, 'blocked')
  assert.match(second.result.development.summary, /work of celeborn/)

  const failed = await quest(both, { galadriel: [null] })
  assert.equal(failed.result.status, 'failed')
  assert.equal(failed.result.failedAgent, 'galadriel')
  assert.deepEqual(failed.result.filesChanged, ['work of celeborn.txt'])
  assert.equal(failed.result.development.summary, 'Celeborn: work of celeborn')
})

test('defects and security findings go back to every developer', async () => {
  const { result, order, tasks } = await quest(both, {
    boromir: [defects('the API answers 500'), tested()],
    legolas: [reviewed({ status: 'changes_required', blockingFindings: ['innerHTML with user data'] }), reviewed()],
  })
  assert.equal(result.status, 'approved')
  assert.equal(result.rounds, 3)
  assert.deepEqual(order, [
    'celeborn', 'galadriel', 'boromir',
    'celeborn', 'galadriel', 'boromir', 'legolas',
    'celeborn', 'galadriel', 'boromir', 'legolas',
  ])
  for (const name of ['celeborn', 'galadriel']) {
    assert.match(tasks(name)[1], /fix only those in your code[\s\S]*Fix these problems:[\s\S]*the API answers 500/)
    assert.match(tasks(name)[2], /Fix these problems:[\s\S]*innerHTML with user data/)
  }
  assert.match(tasks('boromir')[1], /which Celeborn and Galadriel were asked to fix/)
  assert.equal(result.history.filter((entry) => entry.open).length, 0)
})

test('the limit of rounds also holds with several developers', async () => {
  const { result, order } = await quest(both, { boromir: [defects('still broken')] })
  assert.equal(result.status, 'rounds_exhausted')
  assert.equal(order.filter((name) => name !== 'boromir').length, 6)
  assert.ok(!order.includes('legolas'))
})

test('a later quest keeps the work and the open problems of the developers', async () => {
  const first = await quest(both, { boromir: [defects('wrong total')] })
  const next = await quest({ ...both, knowledge: JSON.stringify(first.result) })
  assert.equal(next.result.quest, 2)
  assert.deepEqual(next.result.knowledgeWarnings, [])
  assert.match(next.tasks('celeborn')[0], /Problems still open[\s\S]*wrong total/)
  assert.match(next.tasks('galadriel')[0], /Celeborn, quest 1, round 1: work of celeborn/)

  // A developer new to the request is told whose work it is, not that it is his.
  const aragorn = await quest({ ...java, knowledge: first.result })
  assert.deepEqual(aragorn.result.knowledgeWarnings, [])
  assert.match(aragorn.tasks('aragorn')[0], /The work of the developers so far/)
  assert.doesNotMatch(aragorn.tasks('aragorn')[0], /Your previous work/)
})

test('knowledge is collected from each developer under its name', async () => {
  const { result, tasks } = await quest(both, {
    celeborn: [developed('api', { knowledgeForBilbo: ['the API is versioned'] })],
    galadriel: [developed('screen', { knowledgeForBilbo: ['the screen uses signals'] })],
  })
  assert.match(tasks('galadriel')[0], /K1 \(celeborn, round 1\): the API is versioned/)
  assert.deepEqual(result.knowledgeForBilbo.map((item) => item.agent), ['celeborn', 'galadriel'])
})

test('a developer is told of the earlier ones who are not in the quest', async () => {
  const note = /worked on this request earlier and (is|are) not in this quest\. Of any problems below fix only those in your code/
  const first = await quest(both, { boromir: [defects('wrong total')] })

  // Alone, and still told to leave the code of the other one.
  const front = await quest({ request, developers: ['galadriel'], knowledge: first.result })
  assert.match(front.tasks('galadriel')[0], /Celeborn worked on this request earlier and is not in this quest\./)
  assert.match(front.tasks('galadriel')[0], note)
  assert.match(front.tasks('galadriel')[0], /Problems still open[\s\S]*wrong total/)
  assert.doesNotMatch(front.tasks('galadriel')[0], /developers of this request work in this order/)

  const aragorn = await quest({ ...java, knowledge: first.result })
  assert.match(aragorn.tasks('aragorn')[0], /Celeborn and Galadriel worked on this request earlier and are not in this quest\./)

  // No note when everyone who worked is in the quest, or has not worked yet.
  const same = await quest({ ...both, knowledge: first.result })
  for (const name of both.developers) assert.doesNotMatch(same.tasks(name)[0], note)
  const alone = await quest(java, { boromir: [defects('x'), tested()] })
  for (const task of alone.tasks('aragorn')) assert.doesNotMatch(task, note)
})

// Approval of dependencies.
const asking = (name, extra = {}) =>
  developed(name, { status: 'needs_approval', filesChanged: [], additions: [`${name}-lib 1.0`], ...extra })
const rejected = reviewed({ status: 'changes_required', summary: 'lookalike', blockingFindings: ['typosquat'] })

test('a developer waits for Legolas and is told his verdict before anyone tests', async () => {
  const { result, order, tasks } = await quest(both, {
    celeborn: [asking('api'), developed('api', { buildChanges: ['api-lib 1.0'] })],
  })
  assert.equal(result.status, 'approved')
  assert.deepEqual(order, ['celeborn', 'legolas', 'celeborn', 'galadriel', 'boromir', 'legolas'])
  assert.match(tasks('legolas')[0], /Celeborn wants to add or update[\s\S]*None has been installed yet[\s\S]*> api-lib 1\.0/)
  assert.match(tasks('celeborn')[1], /Legolas approved these additions[\s\S]*> api-lib 1\.0/)
  // The verdict is for who asked only.
  for (const name of ['galadriel', 'boromir']) assert.doesNotMatch(tasks(name)[0], /Legolas approved these additions/)
  assert.match(tasks('legolas')[1], /Additions you approved:\n> Celeborn: api-lib 1\.0/)
  assert.match(tasks('legolas')[1], /What the developers report having added or updated:\n> api-lib 1\.0/)
  assert.deepEqual(result.developerBuildChanges, ['api-lib 1.0'])
})

test('additions in a report that says it is finished still need the approval', async () => {
  for (const status of ['done', 'no_changes']) {
    const { order } = await quest(java, { aragorn: [asking('x', { status }), developed('x')] })
    assert.deepEqual(order.slice(0, 3), ['aragorn', 'legolas', 'aragorn'], status)
  }
})

test('a rejection reaches the developer with the reasons', async () => {
  const { result, tasks } = await quest(java, {
    aragorn: [asking('x'), developed('without it')],
    legolas: [rejected, reviewed()],
  })
  assert.equal(result.status, 'approved')
  assert.match(tasks('aragorn')[1], /did not approve these additions[\s\S]*> x-lib 1\.0[\s\S]*> lookalike[\s\S]*> typosquat/)
  assert.match(tasks('legolas')[1], /Additions you approved: none/)
  assert.equal(result.history.filter((entry) => entry.open).length, 0)
})

test('a third request of the same developer in a round blocks the quest', async () => {
  const { result, order } = await quest(both, { celeborn: [asking('api')] })
  assert.equal(result.status, 'blocked')
  assert.deepEqual(order, ['celeborn', 'legolas', 'celeborn', 'legolas', 'celeborn'])
  assert.match(result.development.openQuestions.at(-1), /Celeborn still needs an approval of dependencies: api-lib 1\.0/)
})

test('the limit of requests counts again for each developer and round', async () => {
  const twice = (name) => [asking(name), asking(name), developed(name)]
  const { result } = await quest(both, {
    celeborn: [...twice('api'), ...twice('api')],
    galadriel: [...twice('screen'), ...twice('screen')],
    boromir: [defects('x'), tested()],
  })
  assert.equal(result.status, 'approved')
  assert.equal(result.rounds, 2)
})

test('the quest ends if Legolas does not finish an approval', async () => {
  for (const reply of [null, { status: 'approved' }]) {
    const { result, order } = await quest(java, { aragorn: [asking('x')], legolas: [reply] })
    assert.equal(result.status, 'failed')
    assert.equal(result.failedAgent, 'legolas')
    assert.deepEqual(order, ['aragorn', 'legolas'])
  }
})

test('files listed before the approval are checked even if the last report lists none', async () => {
  const { order } = await quest(java, {
    aragorn: [asking('x', { filesChanged: ['pom.xml'] }), developed('x', { status: 'no_changes', filesChanged: [] })],
  })
  assert.ok(order.includes('boromir'))
})

test('a later quest still shows Legolas what was approved and added', async () => {
  const first = await quest(both, {
    celeborn: [asking('api'), developed('api', { buildChanges: ['api-lib 1.0'] })],
    boromir: [defects('x')],
  })
  const next = await quest({ ...both, knowledge: JSON.stringify(first.result) })
  assert.deepEqual(next.result.knowledgeWarnings, [])
  assert.match(next.tasks('legolas')[0], /Additions you approved:\n> Celeborn: api-lib 1\.0/)
  assert.match(next.tasks('legolas')[0], /added or updated:\n> api-lib 1\.0/)
})

test('a report without the new fields is used, unless it says that nothing changed', async () => {
  const without = (report) => {
    const { additions, buildChanges, ...rest } = report
    return rest
  }
  const done = await quest(java, { aragorn: [without(developed('x'))] })
  assert.equal(done.result.status, 'approved')
  assert.deepEqual(done.result.developerBuildChanges, [])
  const nothing = await quest(java, { aragorn: [without(developed('x', { status: 'no_changes', filesChanged: [] }))] })
  assert.equal(nothing.result.status, 'failed')
  assert.equal(nothing.result.failedAgent, 'aragorn')
})

test('a malformed report of a developer keeps what it says it changed in the build', async () => {
  const report = developed('n', { status: 'no_changes', buildChanges: ['lib 2.0'] })
  delete report.additions
  const { result } = await quest(java, { aragorn: [report] })
  assert.equal(result.status, 'failed')
  assert.deepEqual(result.developerBuildChanges, ['lib 2.0'])
  assert.deepEqual(result.filesChanged, ['n.txt'])
})
