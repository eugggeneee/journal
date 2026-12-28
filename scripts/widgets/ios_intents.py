"""Generate concrete, discoverable native WidgetKit edit forms.

The attributes must be concrete @Parameter properties so Apple's metadata tool
can enumerate them. Never register another gallery kind for a settings form.
"""
# name, localized field label, Swift type, typed default, kinds (None = all)
FIELDS = (
    ('color', 'Цвет', 'JournalAppearance', '.dark', None),
    ('motif', 'Фон', 'JournalMotif?', None, None),
    ('rooms', 'Кабинеты', 'Bool', 'true', {'now', 'schedule'}),
    ('times', 'Время вместо номеров пар', 'Bool', 'true', {'now', 'schedule'}),
    ('statistics', 'Нижняя статистика', 'Bool', 'true', {'now'}),
    ('hidePersonal', 'Скрывать личные данные', 'Bool', 'false', None),
    ('includePauses', 'Отсчёт до обеда и перерывов', 'Bool', 'true', {'now'}),
    ('showTomorrow', 'Показывать завтра после пар', 'Bool', 'true', {'now', 'schedule'}),
)


def source(kind, title):
    fields = [f for f in FIELDS if f[-1] is None or kind in f[-1]]
    # Keep the existing, persisted illustrations property for installed
    # WidgetKit instances. It's NOT in the summary, so only one real
    # background control is shown. Nil distinguishes a legacy config from
    # explicitly selecting the original design after using a solid background.
    members = '\n'.join(
        f'    @Parameter(title:"{label}"'+(f',default:{default}' if default is not None else '')+f') var {name}:{typ}'
        for name, label, typ, default, _ in fields)
    members += '\n    @Parameter(title:"Иллюстрации",default:true) var illustrations:Bool'
    keys = '\n'.join('            \\.$' + f[0] for f in fields)
    initials = ','.join('motif:JournalMotif.effective(motif,legacy:illustrations)' if f[0]=='motif' else f'{f[0]}:{f[0]}' for f in fields)
    return f'''struct Journal{kind.title()}Configuration: WidgetConfigurationIntent, JournalInstanceOptions {{
    static let title: LocalizedStringResource = "{title}"
    static let description = IntentDescription("Настройки только этого виджета. На экране блокировки личные данные всегда скрыты.")
{members}
    static var parameterSummary: some ParameterSummary {{
        Summary {{
{keys}
        }}
    }}
    var options: JournalBoardOptions {{ JournalBoardOptions({initials}) }}
}}
'''
