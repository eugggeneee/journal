"""RemoteViews hierarchy. Every displayed string remains native, selectable by TalkBack."""
from pathlib import Path
from xml.etree import ElementTree as E
A='http://schemas.android.com/apk/res/android'
E.register_namespace('android',A)
PALETTES={'dark':('3A4279','DDE1FF'),'light':('E4E6FF','2B3470'),'amoled':('000000','DDE1FF'),'graphite':('24252C','E3E1E9'),'teal':('00504A','9EF2E6'),'rose':('72374A','FFD9E0'),'purple':('57366B','F6D9FF'),'materialyou':('1F3B2C','C4EFD0')}
def node(tag,id=None,w='wrap_content',h='wrap_content',**k):
    p={'layout_width':w,'layout_height':h,**k}
    if id:p['id']=id if id.startswith('@') else '@+id/'+id
    e=E.Element(tag);e.attrib={f'{{{A}}}{key}':str(v) for key,v in p.items()};return e
def write(p,x):p.parent.mkdir(parents=True,exist_ok=True);E.ElementTree(x).write(p,encoding='utf-8',xml_declaration=True)
def tx(id,size=14,**kw):
    d=dict(textSize=f'{size}sp',textColor='#DDE1FF',fontFamily='sans-serif',includeFontPadding='false',breakStrategy='simple',hyphenationFrequency='none',gravity='center_vertical')
    d.update(kw);return node('TextView',id,**d)
def timer_layout(res,name,root):
    # Font resource families in a TextView are native on API 26+. Older hosts
    # keep the very same accessible TextView and native sans-serif fallback.
    # No bitmap text, launcher-specific font injection or duplicate label.
    timers=[x for x in root.iter('TextView') if x.get('{'+A+'}id')=='@+id/v2_countdown']
    assert len(timers)==1
    write(res/f'layout-v26/{name}.xml',root)
    timers[0].set('{'+A+'}fontFamily','sans-serif')
    write(res/f'layout/{name}.xml',root)

def bitmap(id):
    return node('ImageView',id,w='match_parent',h='match_parent',scaleType='fitXY',importantForAccessibility='no')
def column(id=None,**kw):return node('LinearLayout',id,orientation='vertical',**kw)
# The interactive region stays 48dp; the visible tonal surface is a 36dp
# rounded tile and the glyph is a fixed optical-size vector, not font text.
REFRESH_PATHS={
    'ready':("M19.2,9.7 C18.2,6.25 15.36,4 12,4 C7.58,4 4,7.58 4,12 C4,16.42 7.58,20 12,20 C15.73,20 18.86,17.48 19.73,14 M19.2,4.8 V9.7 H14.2",'2.1'),
    'loading':('M6,12 h0.1 M12,12 h0.1 M18,12 h0.1','3.2'),
    'success':('M5.5,12.5 L10,17 L18.5,8.5','2.3'),
    'error':('M12,5 V14 M12,18 h0.1','2.3'),
}
def refresh_icon(tone,ink,state):
    icon=E.Element('vector',{f'{{{A}}}width':'48dp',f'{{{A}}}height':'48dp',f'{{{A}}}viewportWidth':'48',f'{{{A}}}viewportHeight':'48'})
    E.SubElement(icon,'path',{f'{{{A}}}fillColor':tone,f'{{{A}}}pathData':'M18,6 H30 Q42,6 42,18 V30 Q42,42 30,42 H18 Q6,42 6,30 V18 Q6,6 18,6Z'})
    group=E.SubElement(icon,'group',{f'{{{A}}}translateX':'12',f'{{{A}}}translateY':'12'})
    path,stroke=REFRESH_PATHS[state]
    E.SubElement(group,'path',{f'{{{A}}}fillColor':'#00000000',f'{{{A}}}strokeColor':ink,f'{{{A}}}strokeWidth':stroke,f'{{{A}}}strokeLineCap':'round',f'{{{A}}}strokeLineJoin':'round',f'{{{A}}}pathData':path})
    return icon
def refresh_control(**kw):
    return node('ImageView','v2_refresh',w='48dp',h='48dp',scaleType='fitCenter',visibility='gone',importantForAccessibility='yes',contentDescription='Обновить расписание',**kw)
def generated(res,cards):
    res=Path(res)
    for palette,(bg,fg) in PALETTES.items():
        for v in ('','-v31','-night-v31') if palette=='materialyou' else ('',):
            # Real Material You follows system day/night, not the fixed dark
            # fallback. Keep every generated role aligned with Java text ink.
            night=v=='-night-v31'
            dynamic_surface='@android:color/system_accent1_800' if night else '@android:color/system_accent1_100'
            dynamic_row='@android:color/system_accent1_700' if night else '@android:color/system_accent1_200'
            dynamic_ink='@android:color/system_accent1_100' if night else '@android:color/system_accent1_900'
            for role in ('surface','row','sel','badge'):
                if v:color={'surface':dynamic_surface,'row':dynamic_row,'sel':dynamic_ink,'badge':dynamic_ink}[role]
                else:
                    mix=''.join(f'{round(int(bg[i:i+2],16)*.86+int(fg[i:i+2],16)*.14):02x}' for i in [0,2,4])
                    color='#'+{'surface':bg,'row':mix,'sel':fg,'badge':fg}[role]
                if role=='badge':
                    icon=E.Element('vector',{f'{{{A}}}width':'48dp',f'{{{A}}}height':'48dp',f'{{{A}}}viewportWidth':'100',f'{{{A}}}viewportHeight':'100'});E.SubElement(icon,'path',{f'{{{A}}}fillColor':color,f'{{{A}}}pathData':(Path(__file__).parent/'badge.path').read_text()});write(res/f'drawable{v}/v2_{palette}_{role}.xml',icon);continue
                shape=E.Element('shape',{f'{{{A}}}shape':'rectangle'});E.SubElement(shape,'solid',{f'{{{A}}}color':color})
                E.SubElement(shape,'corners',{f'{{{A}}}radius':'@dimen/v2_widget_radius' if role=='surface' else '11dp'})
                write(res/f'drawable{v}/v2_{palette}_{role}.xml',shape)
            tone=dynamic_row if v else '#'+mix
            ink=dynamic_ink if v else '#'+fg
            for state in REFRESH_PATHS:
                write(res/f'drawable{v}/v2_{palette}_refresh_{state}.xml',refresh_icon(tone,ink,state))
    for layout in ('small','wide','panel','tall'):
        outer=node('FrameLayout','@android:id/background','match_parent','match_parent',background='@drawable/v2_surface',clipToOutline='true')
        outer.append(bitmap('v2_art'));inner=column('v2_body',w='match_parent',h='match_parent',padding='12dp')
        outer.append(inner)
        if layout=='small':
            header=node('LinearLayout','v2_header',w='match_parent',h='match_parent',gravity='center_vertical');inner.append(header)
            header.append(tx('v2_badge',18,w='48dp',h='48dp',gravity='center',background='@drawable/v2_dark_badge',textStyle='bold',maxLines='1'))
            text=column(w='0dp',h='wrap_content',layout_weight='1',paddingStart='8dp');header.append(text)
            for x in [tx('v2_title',15,maxLines='2',textStyle='bold'),tx('v2_detail',12,maxLines='2')]:text.append(x)
        else:
            body=node('LinearLayout','v2_main',w='match_parent',h='0dp',layout_weight='1',orientation='horizontal' if layout=='wide' else 'vertical');inner.append(body)
            left=column('v2_summary',w='0dp' if layout=='wide' else 'match_parent',h='match_parent' if layout=='wide' else 'wrap_content',**({'layout_weight':'1'} if layout=='wide' else {}));body.append(left)
            head=node('LinearLayout',orientation='horizontal',w='match_parent',gravity='center_vertical');left.append(head)
            head.append(tx('v2_badge',13,w='32dp',h='32dp',gravity='center',background='@drawable/v2_dark_badge'))
            labels=column(w='0dp',layout_weight='1',paddingStart='6dp');head.append(labels)
            labels.append(tx('v2_kicker',12,maxLines='2'));labels.append(tx('v2_title',16,maxLines='2',textStyle='bold'))
            if layout=='wide':left.append(node('TextView',w='1dp',h='0dp',layout_weight='1'))
            metric=node('LinearLayout','v2_metric',w='match_parent',gravity='center_vertical',paddingTop='5dp',paddingBottom='4dp');left.append(metric)
            metric.append(tx('v2_number',36,maxLines='1',textStyle='bold'));metric.append(tx('v2_countdown',46,maxLines='1',fontFamily='@font/journal_timer',visibility='gone'))
            info=column('v2_facts',w='0dp',layout_weight='1',paddingStart='6dp');metric.append(info)
            info.append(tx('v2_unit',10,maxLines='1',paddingStart='7dp',paddingEnd='7dp',paddingTop='2dp',paddingBottom='2dp',background='@drawable/v2_dark_row'))
            info.append(tx('v2_detail',12,maxLines='2',layout_marginTop='3dp',paddingStart='7dp',paddingEnd='7dp',paddingTop='3dp',paddingBottom='3dp',background='@drawable/v2_dark_sel'))
            left.append(tx('v2_detail_full',12,maxLines='2',paddingStart='7dp',paddingEnd='7dp',paddingTop='3dp',paddingBottom='3dp',layout_marginBottom='3dp',visibility='gone',background='@drawable/v2_dark_sel'))
            left.append(bitmap('v2_value_scale'));left[-1].set('{'+A+'}layout_height','9dp')
            rail=node('FrameLayout','v2_rail',w='match_parent',h='38dp');left.append(rail);rail.append(bitmap('v2_rail_art'));rail.append(node('LinearLayout','v2_rail_labels',w='match_parent',h='match_parent',gravity='center_vertical'))
            head.append(refresh_control())
            body.append(column('v2_rows',w='0dp' if layout=='wide' else 'match_parent',h='match_parent' if layout=='wide' else 'wrap_content',**({'layout_weight':'1','paddingStart':'8dp'} if layout=='wide' else {'paddingTop':'3dp'})))
            inner.append(tx('v2_stats',11,maxLines='2'))
            metrics=node('LinearLayout','v2_metric_tiles',w='match_parent',gravity='center_vertical',paddingTop='5dp',visibility='gone');inner.append(metrics)
            for i in range(3):
                tile=column('v2_tile_'+str(i),w='0dp',layout_weight='1',paddingStart='7dp',paddingEnd='5dp',paddingTop='5dp',paddingBottom='5dp',**({'layout_marginStart':'3dp'} if i else {}));metrics.append(tile)
                tile.append(tx('v2_tile_label_'+str(i),10,maxLines='2'));tile.append(tx('v2_tile_value_'+str(i),14,maxLines='1',textStyle='bold'))
        if layout=='small':write(res/f'layout/v2_widget_{layout}.xml',outer)
        else:timer_layout(res,f'v2_widget_{layout}',outer)
    # A short countdown is not a tiny decorative badge or a sentence. Its
    # display digits have a dedicated lane; native unit and truthful context
    # share the other lane. Renderer measures every real line before placement.
    short=node('FrameLayout','@android:id/background','match_parent','match_parent',background='@drawable/v2_surface',clipToOutline='true')
    short.append(bitmap('v2_art'))
    lane=node('LinearLayout','v2_body',w='match_parent',h='match_parent',padding='8dp',gravity='center_vertical')
    short.append(lane)
    lane.append(tx('v2_countdown',34,maxLines='1',fontFamily='@font/journal_timer'))
    facts=column(w='0dp',layout_weight='1',paddingStart='8dp')
    lane.append(facts)
    facts.append(tx('v2_unit',13,maxLines='1'))
    facts.append(tx('v2_kicker',11,maxLines='2',visibility='gone'))
    facts.append(tx('v2_title',14,maxLines='2',textStyle='bold',visibility='gone'))
    facts.append(tx('v2_detail',12,maxLines='2',visibility='gone'))
    timer_layout(res,'v2_widget_short_timer',short)
    # Square schedule: the date/freshness and genuine lesson rows are the
    # primary content. A decorative counter and DayBar must not compete with
    # a usable 2×2 schedule. Text and every row remain native.
    square=node('FrameLayout','@android:id/background','match_parent','match_parent',background='@drawable/v2_surface',clipToOutline='true')
    square.append(bitmap('v2_art'))
    square_content=column('v2_body',w='match_parent',h='match_parent',padding='10dp')
    square.append(square_content)
    square_content.append(tx('v2_kicker',12,w='match_parent',maxLines='2'))
    square_content.append(tx('v2_title',16,w='match_parent',maxLines='2',textStyle='bold',visibility='gone'))
    square_content.append(column('v2_rows',w='match_parent'))
    write(res/'layout/v2_widget_square_schedule.xml',square)
    square_row=node('LinearLayout','v2_row',w='match_parent',h='wrap_content',minHeight='28dp',
        layout_marginTop='2dp',gravity='center_vertical',paddingStart='6dp',paddingEnd='6dp',
        paddingTop='2dp',paddingBottom='2dp',background='@drawable/v2_dark_row')
    square_row.append(tx('v2_lead',11,maxLines='1',paddingEnd='4dp'))
    square_row.append(tx('v2_row_title',13,w='0dp',layout_weight='1',maxLines='2'))
    write(res/'layout/v2_widget_square_row.xml',square_row)
    # At maximum font scale, a measured native column reserves the actual value
    # before optional labels and rows instead of compressing competing columns.
    acc=node('FrameLayout','@android:id/background','match_parent','match_parent',background='@drawable/v2_surface',clipToOutline='true')
    acc.append(bitmap('v2_art'))
    content=column('v2_body',w='match_parent',h='match_parent',padding='12dp')
    acc.append(content)
    content.append(tx('v2_kicker',12,w='match_parent',maxLines='2',visibility='gone'))
    content.append(tx('v2_title',15,w='match_parent',maxLines='2',textStyle='bold',visibility='gone'))
    metric=node('LinearLayout','v2_metric',w='match_parent',gravity='center_vertical',visibility='gone');content.append(metric)
    metric.append(tx('v2_number',30,maxLines='1',textStyle='bold',visibility='gone'))
    metric.append(tx('v2_countdown',34,maxLines='1',fontFamily='@font/journal_timer',visibility='gone'))
    metric.append(tx('v2_unit',13,maxLines='1',paddingStart='5dp',visibility='gone'))
    content.append(tx('v2_detail',13,w='match_parent',maxLines='2',visibility='gone'))
    content.append(refresh_control(layout_gravity='end'))
    rail=node('FrameLayout','v2_rail',w='match_parent',h='38dp',visibility='gone');content.append(rail)
    rail.append(bitmap('v2_rail_art'));rail.append(node('LinearLayout','v2_rail_labels',w='match_parent',h='match_parent',gravity='center_vertical'))
    content.append(column('v2_rows',w='match_parent',visibility='gone'))
    timer_layout(res,'v2_widget_accessible',acc)
    entry=node('LinearLayout','v2_row',w='match_parent',gravity='center_vertical',paddingStart='7dp',paddingEnd='7dp',paddingTop='3dp',paddingBottom='3dp',background='@drawable/v2_dark_row',layout_marginTop='3dp')
    entry.append(tx('v2_row_title',13,w='match_parent',maxLines='2'))
    write(res/'layout/v2_widget_accessible_row.xml',entry)
    acc_action=node('LinearLayout','v2_row',w='match_parent',h='48dp',gravity='center_vertical',paddingStart='7dp',paddingEnd='7dp',paddingTop='3dp',paddingBottom='3dp',background='@drawable/v2_dark_row',layout_marginTop='3dp')
    acc_action.append(tx('v2_row_title',13,w='match_parent',maxLines='1',gravity='center'))
    write(res/'layout/v2_widget_accessible_action.xml',acc_action)
    # Horizontal short actions: real independent tap regions; no decorative number instead of actions.
    action=node('FrameLayout','@android:id/background','match_parent','match_parent',background='@drawable/v2_surface',clipToOutline='true')
    action.append(bitmap('v2_art'))
    strip=node('LinearLayout','v2_body',w='match_parent',h='match_parent',gravity='center_vertical',padding='8dp')
    action.append(strip)
    for i in range(3):
        strip.append(tx('v2_short_action_'+str(i),15,w='0dp',h='48dp',layout_weight='1',maxLines='2',textStyle='bold',gravity='center',background='@drawable/v2_dark_row',**({'layout_marginStart':'3dp'} if i else {})))
    write(res/'layout/v2_widget_short_actions.xml',action)
    row=node('LinearLayout','v2_row',w='match_parent',h='wrap_content',minHeight='36dp',layout_marginBottom='3dp',gravity='center_vertical',paddingStart='7dp',paddingEnd='7dp',background='@drawable/v2_dark_row')
    row.append(tx('v2_lead',12,maxLines='2',paddingEnd='5dp'));row.append(tx('v2_row_title',15,w='0dp',layout_weight='1',maxLines='2'));row.append(tx('v2_tail',11,maxLines='2',paddingStart='3dp'))
    write(res/'layout/v2_widget_row.xml',row)
    # Four schedule rows in a 180dp pane need real room for rounded pixel
    # widths, multiline native text, and margins. Do not squeeze unrelated
    # record/action widgets into the lesson-specific compact geometry.
    row.set('{'+A+'}layout_marginBottom','2dp')
    write(res/'layout/v2_widget_lesson_row.xml',row)
    row.set('{'+A+'}layout_marginBottom','3dp')
    # All actual quick-action buttons retain a 48dp touch target, including
    # standard non-accessibility font sizes and tall/landscape families.
    row.set('{'+A+'}minHeight','48dp')
    write(res/'layout/v2_widget_action_row.xml',row)
    write(res/'layout/v2_rail_label.xml',tx('v2_rail_label',13,w='wrap_content',h='match_parent',gravity='center',maxLines='1',textStyle='bold',importantForAccessibility='no'))
    for key,title in cards.items():
        # Accessible gallery previews do not depend on the owner's stored data.
        p=column(w='match_parent',h='match_parent',gravity='center_vertical',padding='16dp',background='@drawable/v2_surface')
        p.append(tx('v2_preview_title',22,text=title,textStyle='bold'));p.append(tx('v2_preview_help',13,text='@string/v2_'+key+'_desc',maxLines='3'))
        write(res/f'layout/v2_preview_{key}.xml',p)
        icon=E.Element('vector',{f'{{{A}}}width':'96dp',f'{{{A}}}height':'72dp',f'{{{A}}}viewportWidth':'96',f'{{{A}}}viewportHeight':'72'})
        for color,path in [('#3A4279','M20,0H76Q96,0 96,20V52Q96,72 76,72H20Q0,72 0,52V20Q0,0 20,0Z'),('#DDE1FF','M18,15H35Q41,15 41,21V38Q41,44 35,44H18Q12,44 12,38V21Q12,15 18,15Z M48,22h33v5h-33z M48,32h24v4h-24z M14,53h65v4h-65z')]:
            E.SubElement(icon,'path',{f'{{{A}}}fillColor':color,f'{{{A}}}pathData':path})
        write(res/f'drawable/v2_gallery_{key}.xml',icon)
