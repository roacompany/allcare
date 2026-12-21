// 가족 공유 규칙 테스트 — 에뮬레이터 + @firebase/rules-unit-testing
// 결함(2026-09-05 라이브와 동일): 아무나 invites 를 열거하고, 초대코드 없이
// sharedAccess 를 위조해 남의 아기 기록에 닿는다. 아래 1·2·3·6·7·소유자-mismatch
// 는 「고치기 전」 규칙에서 FAIL(침입이 성공하므로) = RED. 규칙을 고치면 전부 GREEN.
import { test, before, after, beforeEach } from 'node:test';
import { readFileSync } from 'node:fs';
import {
  initializeTestEnvironment, assertFails, assertSucceeds,
} from '@firebase/rules-unit-testing';
import {
  doc, setDoc, getDoc, getDocs, deleteDoc, updateDoc, collection, query, where, limit, Timestamp,
} from 'firebase/firestore';

const OWNER = 'ownerA';
const BABY = 'babyX';
const CODE = 'ABC234';
const DOCID = `${OWNER}_${BABY}`; // sharedAccess 문서 ID 규약
const future = () => Timestamp.fromMillis(Date.now() + 7 * 864e5);
const past = () => Timestamp.fromMillis(Date.now() - 864e5);

let env;

before(async () => {
  env = await initializeTestEnvironment({
    projectId: 'demo-babycare',
    firestore: {
      rules: readFileSync('../firestore.rules', 'utf8'),
      host: '127.0.0.1',
      port: 8080,
    },
  });
});
after(async () => { await env.cleanup(); });
beforeEach(async () => { await env.clearFirestore(); });

// 규칙을 우회해 초기 데이터를 심는다(실제 발급된 초대 등).
async function seedInvite({ code = CODE, owner = OWNER, baby = BABY, isUsed = false, exp = future() } = {}) {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'invites', code), {
      code, ownerUserId: owner, babyId: baby, babyName: '아기',
      createdAt: Timestamp.now(), expiresAt: exp, isUsed,
    });
  });
}
function sharedAccessPayload(extra = {}) {
  return {
    ownerUserId: OWNER, babyId: BABY, babyName: '아기',
    role: 'editor', joinedAt: Timestamp.now(), ...extra,
  };
}

// ── 침입 차단 ──────────────────────────────────────────────

test('1. 침입자가 초대코드 없이 sharedAccess 를 위조 생성 — 거부', async () => {
  await seedInvite();
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(setDoc(doc(intr, 'users', 'intruder', 'sharedAccess', DOCID),
    sharedAccessPayload())); // inviteCode 없음
});

test('2. 침입자가 틀린 초대코드로 sharedAccess 생성 — 거부', async () => {
  await seedInvite();
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(setDoc(doc(intr, 'users', 'intruder', 'sharedAccess', DOCID),
    sharedAccessPayload({ inviteCode: 'WRONG9' })));
});

test('3. 아무나 invites 컬렉션을 열거 — 거부', async () => {
  await seedInvite();
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(getDocs(collection(intr, 'invites')));
});

test('6. 만료된 초대로 sharedAccess 생성 — 거부', async () => {
  await seedInvite({ exp: past() });
  const fam = env.authenticatedContext('family').firestore();
  await assertFails(setDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID),
    sharedAccessPayload({ inviteCode: CODE })));
});

test('7. 이미 쓴 초대(isUsed=true)로 sharedAccess 생성 — 거부', async () => {
  await seedInvite({ isUsed: true });
  const fam = env.authenticatedContext('family').firestore();
  await assertFails(setDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID),
    sharedAccessPayload({ inviteCode: CODE })));
});

test('소유자가 code≠문서ID 로 초대 생성 — 거부(문서ID=code 규약)', async () => {
  const own = env.authenticatedContext(OWNER).firestore();
  await assertFails(setDoc(doc(own, 'invites', 'MISMAT'), {
    code: 'OTHER1', ownerUserId: OWNER, babyId: BABY, babyName: '아기',
    createdAt: Timestamp.now(), expiresAt: future(), isUsed: false,
  }));
});

// ── 정상 흐름 허용 ─────────────────────────────────────────

test('4. 유효한 초대로 가족이 sharedAccess 생성 — 허용', async () => {
  await seedInvite();
  const fam = env.authenticatedContext('family').firestore();
  await assertSucceeds(setDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID),
    sharedAccessPayload({ inviteCode: CODE })));
});

test('5. 소유자가 자기 초대를 생성(문서ID=code) — 허용', async () => {
  const own = env.authenticatedContext(OWNER).firestore();
  await assertSucceeds(setDoc(doc(own, 'invites', CODE), {
    code: CODE, ownerUserId: OWNER, babyId: BABY, babyName: '아기',
    createdAt: Timestamp.now(), expiresAt: future(), isUsed: false,
  }));
});

test('5b. 침입자가 남의 ownerUserId 로 초대 생성 — 거부', async () => {
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(setDoc(doc(intr, 'invites', 'HACK01'), {
    code: 'HACK01', ownerUserId: OWNER, babyId: BABY, babyName: '아기',
    createdAt: Timestamp.now(), expiresAt: future(), isUsed: false,
  }));
});

test('수락자가 code 를 아는 단건 조회(get) — 허용', async () => {
  await seedInvite();
  const fam = env.authenticatedContext('family').firestore();
  await assertSucceeds(getDoc(doc(fam, 'invites', CODE)));
});

// ── 기존 공유 하위호환 ─────────────────────────────────────

test('8. 기존 공유(inviteCode 없는 sharedAccess)로 아기 기록 읽기 — 허용', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    const db = ctx.firestore();
    await setDoc(doc(db, 'users', 'family', 'sharedAccess', DOCID), sharedAccessPayload());
    await setDoc(doc(db, 'users', OWNER, 'babies', BABY), { name: '아기' });
    await setDoc(doc(db, 'users', OWNER, 'babies', BABY, 'activities', 'a1'), { type: 'feeding_bottle' });
  });
  const fam = env.authenticatedContext('family').firestore();
  await assertSucceeds(getDoc(doc(fam, 'users', OWNER, 'babies', BABY, 'activities', 'a1')));
});

// 캘린더가 한 주의 점을 찍을 때 보내는 네 물음(점검표 178) — 할 일만 로그인한 사람의 자리에 묻는 까닭.
test('8a. 초대받은 가족의 캘린더 — 아기의 기록·병원·접종은 주인의 자리에서 허용, 할 일은 자기 자리만 허용', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'family', 'sharedAccess', DOCID), sharedAccessPayload());
  });
  const fam = env.authenticatedContext('family').firestore();
  for (const name of ['activities', 'hospitalVisits', 'vaccinations']) {
    await assertSucceeds(getDocs(collection(fam, 'users', OWNER, 'babies', BABY, name)));
  }
  const openTodos = (uid) => query(collection(fam, 'users', uid, 'todos'), where('isCompleted', '==', false), limit(50));
  await assertFails(getDocs(openTodos(OWNER)));
  await assertSucceeds(getDocs(openTodos('family')));
});

test('8b. 기존 공유(inviteCode 없는 composite)의 update·delete 는 본인이 가능 — 하위호환 관리', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', 'family', 'sharedAccess', DOCID), sharedAccessPayload());
  });
  const fam = env.authenticatedContext('family').firestore();
  // 라벨 수정(update) — create 가 아니므로 inviteCode 교차검증 없이 허용되어야 한다
  await assertSucceeds(setDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID),
    sharedAccessPayload({ relationship: 'grandmother' }), { merge: true }));
  // 공유 해제(delete)
  await assertSucceeds(deleteDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID)));
});

test('C1. 레거시 마이그레이션 지점: inviteCode 없는 composite sharedAccess create 는 거부', async () => {
  // fetchSharedAccess 의 UUID→composite 마이그레이션(본인이 자기 레거시를 옮김)이 막히는 바로 그 지점.
  // 앱은 await 로 이 거부를 잡아 레거시 원본을 보존해야 한다(소멸 방지). 레거시 가족을 "살리는" 것은
  // 배포 전 서버측 일괄 마이그레이션의 몫.
  const self = env.authenticatedContext('family').firestore();
  await assertFails(setDoc(doc(self, 'users', 'family', 'sharedAccess', DOCID),
    sharedAccessPayload())); // inviteCode 없음
});

// ── 새 앱(2.8.14~) 초대 받기 전 과정 — 앱이 보내는 순서·모양 그대로 ─────────────
// FamilySharingViewModel.joinFamily: 코드로 단건 조회 → 공유 문서(inviteCode 담음) 만들기 → 초대 「사용함」.
// 문서 모양은 Swift Codable 이 실제로 쓰는 칸 전부(FamilyInvite · SharedBabyAccess — id 칸 포함).
function appInvite(extra = {}) {
  return {
    id: '7D1A0B44-5C2E-4F0B-9E1A-3B2C1D0E9F88', code: CODE, ownerUserId: OWNER, babyId: BABY,
    babyName: '아기', createdAt: Timestamp.now(), expiresAt: future(), isUsed: false, ...extra,
  };
}
function appSharedAccess(uid, extra = {}) {
  return {
    id: DOCID, ownerUserId: OWNER, babyId: BABY, babyName: '아기', role: 'editor',
    joinedAt: Timestamp.now(), relationship: 'father', inviteCode: CODE, ...extra,
  };
}

test('N1. 새 앱 초대 받기 전 과정 — 만들기 → 찾기 → 공유 문서 → 사용함 표시', async () => {
  const own = env.authenticatedContext(OWNER).firestore();
  await assertSucceeds(setDoc(doc(own, 'invites', CODE), appInvite()));
  const fam = env.authenticatedContext('family').firestore();
  const found = await assertSucceeds(getDoc(doc(fam, 'invites', CODE)));
  if (!found.exists() || found.data().isUsed !== false) throw new Error('수락자가 초대를 그대로 읽어야 한다');
  await assertSucceeds(setDoc(doc(fam, 'users', 'family', 'sharedAccess', DOCID), appSharedAccess('family')));
  await assertSucceeds(updateDoc(doc(fam, 'invites', CODE), { isUsed: true }));
  // 공유가 실제로 열렸나 — 아기 기록 읽기
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'users', OWNER, 'babies', BABY, 'activities', 'a1'), { type: 'diaper' });
  });
  await assertSucceeds(getDoc(doc(fam, 'users', OWNER, 'babies', BABY, 'activities', 'a1')));
});

test('N2. 쓴 코드로 다른 사람이 들어오기 — 공유 문서 만들기 거부', async () => {
  await env.withSecurityRulesDisabled(async (ctx) => {
    await setDoc(doc(ctx.firestore(), 'invites', CODE), appInvite({ isUsed: true }));
  });
  const other = env.authenticatedContext('family2').firestore();
  await assertFails(setDoc(doc(other, 'users', 'family2', 'sharedAccess', DOCID), appSharedAccess('family2')));
});

test('N3. 수락자는 「사용함」 칸만 false→true — 다른 칸·되돌리기는 거부', async () => {
  await seedInvite();
  const fam = env.authenticatedContext('family').firestore();
  await assertFails(updateDoc(doc(fam, 'invites', CODE), { expiresAt: Timestamp.fromMillis(Date.now() + 365 * 864e5) }));
  await assertFails(updateDoc(doc(fam, 'invites', CODE), { isUsed: true, babyId: 'otherBaby' }));
  await env.withSecurityRulesDisabled(async (ctx) => {
    await updateDoc(doc(ctx.firestore(), 'invites', CODE), { isUsed: true });
  });
  await assertFails(updateDoc(doc(fam, 'invites', CODE), { isUsed: false }));
});

test('N4. 같은 코드가 이미 남의 초대 — 덮어쓰기 거부(앱은 「초대 코드 생성에 실패」로 다시 만들게 한다)', async () => {
  await seedInvite(); // OWNER 의 초대
  const otherOwner = env.authenticatedContext('ownerB').firestore();
  await assertFails(setDoc(doc(otherOwner, 'invites', CODE),
    appInvite({ ownerUserId: 'ownerB', babyId: 'babyB' })));
});

// ── 소유자는 「자기 초대」만 목록으로 볼 수 있다(2026-11-14 보완) ─────────────────────────
// 2.8.13(손님 판)은 아기 삭제·계정 삭제 끝에 「내가 만든 초대」를 ownerUserId 조건 목록으로 찾아 지운다.
// 11/11 규칙이 목록을 통째로 막아 그 조회가 던지고 → 아기 삭제가 「실패」로 뜨고 사진 정리를 건너뛰었다.
// 열거 구멍(남의 초대 수집)은 계속 닫혀 있어야 한다 — 조건이 「나」인 목록만 연다.
test('O1. 소유자가 자기 초대를 목록으로(ownerUserId == 나) — 허용', async () => {
  await seedInvite();
  const own = env.authenticatedContext(OWNER).firestore();
  await assertSucceeds(getDocs(query(collection(own, 'invites'), where('ownerUserId', '==', OWNER))));
});

test('O2. 소유자가 그 아기의 초대를 목록으로 찾아 지우기 — 허용', async () => {
  await seedInvite();
  const own = env.authenticatedContext(OWNER).firestore();
  await assertSucceeds(getDocs(query(collection(own, 'invites'),
    where('ownerUserId', '==', OWNER), where('babyId', '==', BABY))));
  await assertSucceeds(deleteDoc(doc(own, 'invites', CODE)));
});

test('O3. 침입자가 남의 ownerUserId 로 목록 — 거부', async () => {
  await seedInvite();
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(getDocs(query(collection(intr, 'invites'), where('ownerUserId', '==', OWNER))));
});

test('O4. 침입자가 code·isUsed 조건으로 목록 — 거부', async () => {
  await seedInvite();
  const intr = env.authenticatedContext('intruder').firestore();
  await assertFails(getDocs(query(collection(intr, 'invites'), where('code', '==', CODE))));
  await assertFails(getDocs(query(collection(intr, 'invites'), where('isUsed', '==', false), limit(1))));
});

test('O5. 로그인 없이 자기 것처럼 목록 — 거부', async () => {
  await seedInvite();
  const anon = env.unauthenticatedContext().firestore();
  await assertFails(getDocs(query(collection(anon, 'invites'), where('ownerUserId', '==', OWNER))));
});
