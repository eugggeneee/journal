"""Source contracts; the Apple probe additionally checks placed native roles."""
from pathlib import Path
import unittest

ROOT=Path(__file__).resolve().parents[2]
VIEW=(ROOT/'scripts/widgets/ios_v2/JournalWidgetView.swift').read_text()
PROBE=(ROOT/'scripts/acceptance/Probe.swift').read_text()


def between(source,start,end):
    return source.split(start,1)[1].split(end,1)[0]


class NativeRefreshControlTests(unittest.TestCase):
    def test_one_refresh_app_intent_and_current_displayed_date(self):
        refresh=between(VIEW,'private var refresh:some View','private func region')
        self.assertEqual(VIEW.count('Button(intent:JournalWidgetRefreshIntent('),1)
        self.assertIn('if !safe,let id=card.refreshID',refresh)
        self.assertIn('JournalContent.dayID(card.nowMs,offset:1) ? "tomorrow":"day",displayed:id',refresh)
        self.assertIn('.accessibilityLabel("Обновить расписание")',refresh)
        self.assertIn('Image(systemName:"arrow.clockwise")',refresh)
        self.assertIn('.frame(width:44,height:44).contentShape(Rectangle())',refresh)
        self.assertIn('RoundedRectangle(cornerRadius:11,style:.continuous)',refresh)
        self.assertIn('ink.opacity(mono ? 0.16:0.11)',refresh)
        self.assertNotIn('Color.white',refresh)
        self.assertNotIn('Color.black',refresh)

    def test_changes_is_a_distinct_native_link_not_refresh(self):
        changes=between(VIEW,'private var changes:some View','private var refresh:some View')
        self.assertIn('card.changesLink',changes)
        self.assertIn('Link(destination:url)',changes)
        self.assertIn('Label(String(card.changeCount),systemImage:"list.bullet")',changes)
        self.assertIn('Изменения расписания:',changes)
        self.assertNotIn('circlepath',changes)
        self.assertNotIn('arrow.clockwise',changes)
        self.assertNotIn('Button(intent:',changes)
        self.assertIn('.contentShape(Rectangle())',changes)

    def test_control_slots_stay_disjoint(self):
        # The three normal branches are mutually exclusive inside body; the
        # max-size text and system accessory branches never build refresh.
        self.assertEqual(VIEW.count('region("refresh",'),3)
        hint=between(VIEW,'private func boundedHintLine','private func smallFace')
        self.assertIn('reserve:CGFloat=hasRefresh ? 48:0',hint)
        self.assertIn('region("refresh",44,44)',hint)
        wide=between(VIEW,'private func wideHeader','private func measuredRows')
        self.assertIn('controlGap:CGFloat=4',wide)
        self.assertIn('refreshW:CGFloat=showsRefresh ? 44:0',wide)
        self.assertIn('width-changesW-refreshW-controlGap*CGFloat(controls)',wide)
        medium=between(VIEW,'private func mediumFace','private func expandedHome')
        self.assertIn('HStack(spacing:4)',medium)
        self.assertIn('region("changes",52,44)',medium)
        self.assertIn('region("refresh",44,44)',medium)
        for start,end in [('private func accessibleHome','private func wideHeader'),
                          ('private var accessoryFace','var body: some View')]:
            self.assertNotIn('region("refresh",',between(VIEW,start,end))

    def test_native_renderer_rejects_missing_or_spurious_roles(self):
        # Source-only gate here. Probe validates actual placed regions on
        # every supported native size/state, not just a successful PNG.
        guard=between(PROBE,'let controlsAllowed=','let missing=requiredRoles')
        self.assertIn('!c.locked && !c.options.hidePersonal',guard)
        self.assertIn('card.refreshID != nil',guard)
        self.assertIn('card.changesLink != nil',guard)
        self.assertIn('names.contains("refresh")==needsRefresh',guard)
        self.assertIn('names.contains("changes")==needsChanges',guard)


if __name__=='__main__':unittest.main()
