// SPDX-License-Identifier: GPL-3.0-only
// WCLab UI preview, independent of WeChat. Data from holyean/Huami-Repo.
import SwiftUI
import UniformTypeIdentifiers

struct Pair: Decodable { let key, value: String }
struct LabExperiment: Decodable, Identifiable {
    let id, title: String
    let category, desc: String?
    let keys: [Pair]
    var localizedTitle: String { title }
    var localizedDesc: String? { desc }
}
struct GroupInfo: Decodable, Identifiable {
    let id, title: String
    var localizedTitle: String { title }
}
struct Catalog: Decodable { let features: [LabExperiment]; let categories: [GroupInfo] }
struct Plan: Codable { var original = [String:String](); var selected = Set<String>() }
struct Snapshot: Identifiable, Codable { var id = UUID(); var date = Date(); let plan: Plan }
struct ExportJSON: FileDocument {
    static var readableContentTypes: [UTType] { [.json] }
    var data: Data
    init(_ values: [String:String]) {
        data = (try? JSONSerialization.data(withJSONObject: values, options: [.prettyPrinted, .sortedKeys])) ?? Data()
    }
    init(configuration: ReadConfiguration) throws { data = configuration.file.regularFileContents ?? Data() }
    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper { FileWrapper(regularFileWithContents: data) }
}
@MainActor final class WCLabStore: ObservableObject {
    let experiments: [LabExperiment]
    let categories: [GroupInfo]
    @Published var plan: Plan { didSet { refresh() } }
    @Published var backups: [Snapshot] {
        didSet { UserDefaults.standard.set(try? JSONEncoder().encode(backups), forKey: "saved") }
    }
    private(set) var keyValues: [String:String] = [:]
    private(set) var changes: [String:String] = [:]
    @Published var notice: String?
    init() {
        let catalog = Bundle.main.url(forResource:"WCLabFeatures",withExtension:"json")
            .flatMap { try? Data(contentsOf:$0) }.flatMap { try? JSONDecoder().decode(Catalog.self,from:$0) }
        experiments = catalog?.features ?? []
        categories = catalog?.categories ?? []
        plan = UserDefaults.standard.data(forKey:"current").flatMap { try? JSONDecoder().decode(Plan.self,from:$0) } ?? Plan()
        backups = UserDefaults.standard.data(forKey:"saved").flatMap { try? JSONDecoder().decode([Snapshot].self,from:$0) } ?? []
        refresh()
        if catalog == nil { notice = "内置清单读取失败" }
    }
    private func refresh() {
        changes = [:]
        for f in experiments where plan.selected.contains(f.id) {
            for v in f.keys { changes[v.key] = v.value }
        }
        keyValues = plan.original.merging(changes) { _, new in new }
        UserDefaults.standard.set(try? JSONEncoder().encode(plan), forKey:"current")
    }
    func setExperiment(_ f: LabExperiment, enabled: Bool) {
        if enabled { plan.selected.insert(f.id) } else { plan.selected.remove(f.id) }
    }
    func save() { backups.insert(Snapshot(plan:plan),at:0); backups = Array(backups.prefix(15)) }
    func read(_ url: URL) throws {
        let scoped = url.startAccessingSecurityScopedResource()
        defer { if scoped { url.stopAccessingSecurityScopedResource() } }
        let allowed = Set(experiments.flatMap { $0.keys.map(\.key) })
        guard let dict = try JSONSerialization.jsonObject(with:Data(contentsOf:url)) as? [String:Any] else { throw CocoaError(.fileReadCorruptFile) }
        var raw = [String:String]()
        for (k,v) in dict where allowed.contains(k) {
            if let s = v as? String { raw[k] = s }
            else if let n = v as? NSNumber { raw[k] = n.stringValue }
        }
        guard !raw.isEmpty else { throw CocoaError(.fileReadCorruptFile) }
        if !plan.selected.isEmpty || !plan.original.isEmpty { save() }
        plan = Plan(original: raw)
        notice = "已导入 \(raw.count) 个可识别的键。已匹配的原值只读。"
    }
}
struct ExperimentDetailSheet: View {
    let experiment: LabExperiment
    @EnvironmentObject var store: WCLabStore
    @Environment(\.dismiss) var dismiss
    var body: some View {
        NavigationStack {
            List {
                Text(experiment.desc ?? "")
                ForEach(experiment.keys,id:\.key) { pair in
                    VStack(alignment:.leading,spacing:8) {
                        Text(pair.key).font(.footnote.monospaced()).textSelection(.enabled)
                        Text("原值 \(store.plan.original[pair.key] ?? "未提供")    预览 \(store.keyValues[pair.key] ?? "未提供")    目标 \(pair.value)")
                    }
                }
            }.navigationTitle(experiment.title).navigationBarTitleDisplayMode(.inline)
                .toolbar { Button("完成") { dismiss() } }
        }
    }
}
@main struct PreviewApp: App {
    var body: some Scene { WindowGroup { ContentView() } }
}
struct ContentView: View {
    @StateObject private var store = WCLabStore()
    @State private var selectedTab = 0
    @State private var labScope: LabScope = .all
    @State private var browserReset = UUID()
    @State private var importing = false
    @State private var exporting = false
    @State private var reset = false
    @AppStorage("ui.confirmCaution") private var confirm = true
    var body: some View {
        TabView(selection: $selectedTab) {
            NavigationStack { home }.tabItem { Label("实验室", systemImage:"square.grid.2x2.fill") }.tag(0)
            NavigationStack { LabBrowser(scope:$labScope).id(browserReset) }.tabItem { Label("实验库",systemImage:"testtube.2") }.tag(4)
            NavigationStack { keys }.tabItem { Label("键值",systemImage:"slider.horizontal.3") }.tag(1)
            NavigationStack { saved }.tabItem { Label("备份",systemImage:"clock.arrow.circlepath") }.tag(2)
            NavigationStack { about }.tabItem { Label("关于",systemImage:"info.circle.fill") }.tag(3)
        }.environmentObject(store).tint(Color(red:0.025,green:0.71,blue:0.38))
            .fileImporter(isPresented:$importing,allowedContentTypes:[.json]) { result in
                do { try store.read(result.get()) }
                catch { store.notice = "未导入。请选择包含已知键的明文 JSON。" }
            }
            .fileExporter(isPresented:$exporting,document:ExportJSON(store.changes),contentType:.json,defaultFilename:"WCLab-Selection") { result in
                if case .failure(let e) = result { store.notice = e.localizedDescription }
            }
            .alert("WCLab Preview",isPresented:Binding(get:{store.notice != nil},set:{if !$0 {store.notice=nil}})) {
                Button("好",role:.cancel){}
            } message: { Text(store.notice ?? "") }
    }
    private var keys: some View {
        List {
            Section {
                Button("导出选中的 \(store.changes.count) 个键") { exporting = true }.disabled(store.changes.isEmpty)
                Button("导入明文 JSON 作为原值") { importing = true }
            } footer: { Text("导出仅含本次选择的键。导入新原值前会自动备份现有方案。") }
            ForEach(store.experiments.filter {store.plan.selected.contains($0.id)}) { f in
                Section(f.title) {
                    ForEach(f.keys,id:\.key) { key in
                        VStack(alignment:.leading) {
                            Text(key.key).font(.caption.monospaced()).textSelection(.enabled)
                            Text("\(store.plan.original[key.key] ?? "未提供") → \(key.value)")
                        }
                    }
                    Button("移除此项") { store.setExperiment(f,enabled:false) }
                }
            }
        }.navigationTitle("键值")
    }
    private var saved: some View {
        List {
            Section {
                Button("备份当前预览方案") { store.save() }
                Button("清空当前方案",role:.destructive) { reset = true }
            } footer: { Text("只保留最近 15 份本机方案。清空前会自动备份。") }
            ForEach(store.backups) { b in
                VStack(alignment:.leading,spacing:8) {
                    Text(b.date.formatted()).font(.headline)
                    Text("原值 \(b.plan.original.count) 个 · 已选 \(b.plan.selected.count) 项").foregroundStyle(.secondary)
                    Button("恢复此方案") { store.save(); store.plan = b.plan; selectedTab = 1 }.buttonStyle(.borderless)
                }
            }.onDelete { store.backups.remove(atOffsets:$0) }
        }.navigationTitle("备份")
            .confirmationDialog("清空当前方案？",isPresented:$reset) {
                Button("备份并清空",role:.destructive) { store.save(); store.plan = Plan() }
            }
    }
    private var about: some View {
        List {
            Section("WCLab Preview 1.0") {
                Text("独立 SwiftUI 预览。仅读取内置清单及你选择的文件，不连接微信。方案与备份留在本机。")
                Text("实验状态按整组键值严格匹配。开关只改变预览方案，已匹配的导入值只读。")
                Text("精选包含原有 33 项和建议试用的 11 项。新见的 179 个键对应 178 项实验。风险提示来自清单说明。")
            }
            Section("数据与许可") {
                Text("holyean/Huami-Repo · 8958a68\nhuami1314/WCLab · GPL-3.0-only")
                if let url = Bundle.main.url(forResource:"LICENSE",withExtension:"txt"),
                   let license = try? String(contentsOf:url,encoding:.utf8) {
                    NavigationLink("查看许可") { ScrollView { Text(license).font(.footnote).padding() } }
                }
            }
        }.navigationTitle("关于")
    }
}

// MARK: - Dashboard and experiment browser (GPL-3.0-only)

private enum LabScope: String, CaseIterable, Identifiable {
    case all = "全部", picks = "精选推荐", recent = "8.0.81 新见"
    case enabled = "已匹配", inverse = "反向", caution = "建议保留", test = "待验证"
    var id: String { rawValue }
    var color: Color {
        switch self {
        case .picks: return .green
        case .recent: return .blue
        case .enabled: return .orange
        case .inverse: return .purple
        case .caution: return .red
        case .test: return .indigo
        case .all: return .primary
        }
    }
    var symbol: String {
        switch self {
        case .all: return "square.grid.2x2"
        case .picks: return "star.fill"
        case .recent: return "sparkles"
        case .enabled: return "checkmark.circle.fill"
        case .inverse: return "arrow.left.arrow.right"
        case .caution: return "exclamationmark.shield"
        case .test: return "questionmark.circle"
        }
    }
    // Stable IDs, independent of the order and language of the remote catalog.
    static let featuredIDs: Set<String> = [
        "clicfg_ios26_redesign_enabled",
        "clicfg_video_msg_new_interaction",
        "clicfg_main_frame_menu_search_entry",
        "clicfg_main_session_aggregation_enable",
        "clicfg_apns_content_new_setting_ui",
        "dark_bubble_style",
        "new_contacts_search",
        "clicfg_new_friend_time_display_open_switch",
        "clicfg_chat_album_pagesheet_mode",
        "clicfg_voip_open_contact_profile",
        "clicfg_voip_mp_horizontal_split_ios",
        "clicfg_voip_float_card_layout_wrap_ios",
        "clicfg_voip_non_duo_layout_menu_ios",
        "fav_multi_select_send",
        "clicfg_voice_trans_emoji_recommend",
        "clicfg_voice_trans_at_user",
        "clicfg_image_edit_add_to_emoticon",
        "clicfg_multimsg_copy_open_type",
        "clicfg_msg_media_group_enabled",
        "moments_hdr_videos",
        "clicfg_moments_publish_progress_enable",
        "moments_flutter_user_page",
        "moments_like_easter_egg",
        "moments_like_easter_egg_confetti",
        "moments_post_without_action_sheet",
        "clicfg_voip_ignore_ability_enhancement",
        "clicfg_fav_turn_to_note_in_longclick_ios_enable",
        "clicfg_fav_live_photo_ios",
        "clicfg_contact_remark_voice_input_open_switch",
        "clicfg_ting_single_audio_auto_play",
        "clicfg_quick_edit_contact_remark_switch",
        "clicfg_inviter_user_all_member_can_see",
        "clicfg_login_passkey_entry_ios",
        "clicfg_c2c_sight_auto_macro_switch_function_enabled",
        "clicfg_enable_schedule_v3",
        "clicfg_chatroom_at_info_copy_enable",
        "clicfg_voice_msg_session_auto_translate",
        "clicfg_msg_batch_revoke_enable",
        "clicfg_enable_local_ocr_for_longpress_image_ios",
        "clicfg_fav_pin_top_enable",
        "clicfg_fav_origin_img_video_ios_enable",
        "clicfg_moments_live_photo_can_play_live_photos",
        "clicfg_videomsg_rawvideo_close",
        "VoiceNoiseSuppression",
    ]
    static let recentKeys: Set<String> = [
        "clicfg_c2c_sight_auto_macro_use_normal_session_enable",
        "clicfg_c2c_sight_lens_switch_transition_enable",
        "clicfg_c2c_sight_take_photo_opt_lock_3a_enable",
        "clicfg_voip_magnify_and_camera_zoom_ios",
        "clicfg_fav_live_photo_ios",
        "clicfg_enable_schedule_v3",
        "clicfg_enable_schedule_alarm",
        "clicfg_enable_schedule_new",
        "clicfg_enable_schedule_repeat_alarm",
        "clicfg_voip_non_duo_layout_menu_ios",
        "clicfg_voip_float_card_layout_wrap_ios",
        "clicfg_moments_publish_progress_enable",
        "clicfg_image_edit_add_to_emoticon",
        "clicfg_voice_trans_at_user",
        "clicfg_c2c_sight_audio_optimize_enable",
        "clicfg_c2c_sight_capture_config_report_enable",
        "clicfg_c2c_sight_force_takepictureopt",
        "clicfg_c2c_sight_photo_opt_freeze_frame_quick_return_en",
        "clicfg_c2c_sight_photo_return_hold_frame_enable",
        "clicfg_c2c_sight_take_photo_first",
        "clicfg_c2c_sight_take_photo_prepare_enable",
        "clicfg_album_send_instant_dismiss",
        "clicfg_ios26_redesign_enabled",
        "clicfg_ipad_multiwindow_ios26_enable",
        "clicfg_ipad_main_window_inactive_notification_enable",
        "clicfg_notification_enable_multi_level_ios",
        "clicfg_enable_setting_device_version_preview",
        "clicfg_unread_aggregation_filter_enable",
        "clicfg_ios_fts_home_image_msg_search_enabled",
        "clicfg_ios_websearch_duo_new_style",
        "clicfg_ios_websearch_teach_flutter",
        "clicfg_fts_taskbar_desktop_search_sticky_ios",
        "clicfg_fts_xiaowei_guide_word_enabled_ios",
        "clicfg_fts_xiaowei_guide_word_skip_cache_ttl_ios",
        "clicfg_recommend_remark_backend_prompt",
        "clicfg_chatroom_at_minitool_entry",
        "clicfg_chatroom_tool_minitool_enable",
        "clicfg_enable_schedule_edit",
        "clicfg_enable_schedule_repeat",
        "clicfg_enable_schedule_biz_recommend_date",
        "clicfg_schedule_wa",
        "clicfg_voice_trans_server_emoji_recommend",
        "clicfg_voice_trans_tail_diff_show_selection",
        "clicfg_voice_trans_tail_diff_simultaneous",
        "clicfg_voice_msg_session_auto_translate",
        "clicfg_speak_text_setting_open",
        "clicfg_chat_speak_msg_ilink_tts",
        "clicfg_chat_dictation_keep_icon_after_paste",
        "clicfg_dictation_icon_keep_on_input_panel_ios",
        "clicfg_chat_dictation_offline_shadow",
        "clicfg_chat_dictation_raw_context_async_opt",
        "clicfg_chatting_voice_dialect_precheck",
        "clicfg_chatting_voice_dialect_precheck_dispatch",
        "clicfg_chatting_voice_dialect_send_precheck",
        "clicfg_dialect_chat_dictation_recognize",
        "clicfg_dialect_chat_press_recognize",
        "clicfg_dialect_chat_swipe_up_recognize",
        "clicfg_dialect_chat_feedback_tip_disable",
        "clicfg_dialect_chat_quick_trans_tip_wording_disable",
        "clicfg_msg_media_group_fold_tips_enabled",
        "clicfg_video_msg_new_interaction",
        "clicfg_video_normalize_mirror_transform",
        "clicfg_livephoto_normalize_mirror_transform",
        "clicfg_ios_media_editor_entrance_animation",
        "clicfg_image_edit_remove_background",
        "clicfg_emoji_hot_data_enabled",
        "clicfg_ask_xiaowei_chat_input_box_ios",
        "clicfg_ask_xiaowei_chat_add_panel_ios",
        "clicfg_ask_xiaowei_chat_all_underline_ios",
        "clicfg_recv_image_copy_ask_xiaowei_ios",
        "clicfg_ai_photo_preview_xiaowei_button_delay",
        "clicfg_ai_photo_opt",
        "clicfg_sns_ask_xiaowei_image_viewer_ios",
        "clicfg_wx_chatbot_recall_push_with_reddot",
        "clicfg_voip_ipad_system_call_enable",
        "clicfg_voip_mp_interruption_recovery_ipad",
        "clicfg_voip_multitalk_page_update_enable",
        "clicfg_fav_recent_used",
        "clicfg_fav_note_ecommerce_types_enabled",
        "clicfg_fav_note_new_types_enabled",
        "clicfg_fav_note_new_types_db_migration_enabled",
        "clicfg_wenote_direct_convert_from_sns_and_c2c_ios",
        "clicfg_moments_ai_cover_enabled",
        "clicfg_moments_like_easter_egg_album_enabled_2026",
        "clicfg_moments_like_easter_egg_confetti_enabled_2026",
        "clicfg_moments_video_independent_queue_enabled",
        "clicfg_ios_sns_dark_long_press_menu",
        "clicfg_status_metoo_notify_ios",
        "clicfg_textstate_ios_enable_notified_users",
        "clicfg_textstate_ios_square_navigation_publish_entry",
        "clicfg_textstate_ios_square_publish_entry_redesign",
        "clicfg_textstate_notify_user_browse_enable",
        "clicfg_status_history_detail_prefetch",
        "clicfg_status_history_detail_use_cache",
        "clicfg_ios_wxa_game_quick_reply_landscape",
        "clicfg_migration_enable_background_task",
        "clicfg_migration_unified_start",
        "clicfg_roam_backup_enable_background_task",
        "clicfg_ad_forbid_dynamic_update_on_pull",
        "clicfg_ad_timeline_dynamic_feed_layout_scale_disabled",
        "clicfg_biz_timeline_setting_use_flutter",
        "clicfg_chatbot_record_cancel_fix",
        "clicfg_chatbot_share_ban_check_enable",
        "clicfg_chatbot_wenote_new_device_id",
        "clicfg_ecs_order_reddot_init_after_service_init_ios",
        "clicfg_ecs_support_req_base_info_v3",
        "clicfg_fav_empty_content_fix_enabled",
        "clicfg_fav_img_wxam_202612_ios",
        "clicfg_finder_19943_subsession_report",
        "clicfg_finder_19943_subsession_tab_context_id",
        "clicfg_finder_box_timeline_pull_refresh_ios",
        "clicfg_finder_bullet_comment_share_enabled",
        "clicfg_finder_bullet_comment_temp_emoji_follow_enabled",
        "clicfg_finder_bullet_follow_speed_mistouch_protection",
        "clicfg_finder_drama_back_tl_guide_enable",
        "clicfg_finder_dynamic_resource_v2_enabled",
        "clicfg_finder_enable_personal_comment_history",
        "clicfg_finder_image_original_enable",
        "clicfg_finder_live_anchor_textstate_enable",
        "clicfg_finder_live_client_status_report_conn_record_ios",
        "clicfg_finder_live_comment_width_expand_ios",
        "clicfg_finder_live_ios_comment_quick_emoji_enable",
        "clicfg_finder_live_layout_sei_frame_disabled",
        "clicfg_finder_live_m2_basic_top_ui_enabled",
        "clicfg_finder_live_pivot_next_frame_preload_enable",
        "clicfg_finder_live_shopshelf_list_preload_enable",
        "clicfg_finder_miaojian_movie_toolbar_redesign_enabled",
        "clicfg_finder_miaojian_recommend_only_enabled",
        "clicfg_finder_music_video_recommend_disk_cache_enabled",
        "clicfg_finder_native_drama_episode_bar_enabled",
        "clicfg_finder_profile_liquid_glass_enabled",
        "clicfg_finder_pub_direct_post_upload_speed_probe_enabled",
        "clicfg_finder_reddot_dsl_font_consistent_line_break",
        "clicfg_finder_reddot_revoke_notify_sync_on_clear",
        "clicfg_findfriend_reddot_enter_on_didappear",
        "clicfg_ios_chat_input_box_info_report",
        "clicfg_ios_f2f_qrcode_forward_to_chat",
        "clicfg_ios_filter_same_wifi_reach_bounce",
        "clicfg_ios_magicbrush_forbid_webgpu",
        "clicfg_ios_report_h264_video_bitrate",
        "clicfg_ios_sight_camera_audio_module_isolation_enable",
        "clicfg_jsc2_enable_string_fix27",
        "clicfg_kinda_lite_kit_fetch_balance_ios",
        "clicfg_live_camera_focus_serial_enabled",
        "clicfg_live_camera_fov_square_zoom_align_enabled",
        "clicfg_live_duo_landscape_lock_left_enabled",
        "clicfg_live_duo_scene_change_delayed_orientation_refresh_enabled",
        "clicfg_live_duo_window_safe_area_relayout_enabled",
        "clicfg_live_rotate_portrait_before_exit_below_ios16_disabled",
        "clicfg_magicbrush_v2_ios_scl_unify_name_fallback",
        "clicfg_moments_like_easter_egg_confetti_ignore_active_time_2026",
        "clicfg_mxdiagnostic_memory_exception_should_report",
        "clicfg_reward_direct_ad_view_enable_ios",
        "clicfg_scan_ad_demo",
        "clicfg_scan_ad_location_cache_enable",
        "clicfg_scan_ai_album_confirm_enable",
        "clicfg_scan_ai_camera_greeting",
        "clicfg_scan_ai_camera_greeting_back_ultra_wide",
        "clicfg_scan_ai_camera_greeting_camo_back_uses_3x4",
        "clicfg_scan_ai_camera_greeting_front_ultra_wide",
        "clicfg_scan_ai_code_recognize_enable",
        "clicfg_scan_ai_early_cdn",
        "clicfg_scan_ai_get_anim_enable_v1",
        "clicfg_scan_ai_image_info_collection_enable",
        "clicfg_scan_ai_location_status_bar_enable",
        "clicfg_scan_ai_orientation_diagnostics",
        "clicfg_scan_ai_orientation_tracking",
        "clicfg_scan_ai_photo_crop",
        "clicfg_scan_ai_photo_v2",
        "clicfg_scan_ai_shared_context",
        "clicfg_scan_horizon_all_devices_enable",
        "clicfg_scan_mix_hide_reddot",
        "clicfg_ting_ios_square_exit_terminate_ignore_player",
        "clicfg_ting_xlab_ios_enable_custom_cache_cleaner",
        "clicfg_video_send_power_metrics_enable",
        "clicfg_voice_privacy_protocal",
        "clicfg_weapp_ios_jsapi_log_description_once",
        "clicfg_weapp_ios_preload_state_init_fix",
        "clicfg_wecoin_trace_enable",
    ]
    func accepts(_ item: LabExperiment, _ values: [String: String]) -> Bool {
        let note = item.desc ?? ""
        switch self {
        case .all: return true
        case .picks: return Self.featuredIDs.contains(item.id)
        case .recent: return item.keys.contains { Self.recentKeys.contains($0.key) }
        case .inverse: return item.keys.contains { $0.value == "0" }
        case .enabled: return !item.keys.isEmpty && item.keys.allSatisfy { values[$0.key] == $0.value }
        case .caution: return note.contains("建议保持原状")
        case .test: return note.contains("仅确认") && !note.contains("建议保持原状")
        }
    }
}

private struct LabPills: View {
    @EnvironmentObject private var store: WCLabStore
    let selected: LabScope?
    let select: (LabScope) -> Void
    var body: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 9) {
                ForEach(LabScope.allCases.filter { selected != nil || $0 != .all }) { scope in
                    let count = store.experiments.filter { scope.accepts($0, store.keyValues) }.count
                    Button { select(scope) } label: {
                        HStack(spacing: 5) {
                            Image(systemName: scope.symbol)
                            Text(scope.rawValue)
                            Text(String(count)).monospacedDigit().opacity(0.82)
                        }
                        .font(.subheadline.weight(.semibold)).fixedSize()
                        .foregroundStyle(scope.color)
                        .padding(.horizontal, 12).padding(.vertical, 8)
                        .background(scope.color.opacity(0.12), in: Capsule())
                        .overlay(Capsule().strokeBorder(scope.color, lineWidth: selected == scope ? 1.5 : 0))
                    }
                    .buttonStyle(.plain)
                }
            }
        }
    }
}

private extension View {
    func labPanel() -> some View {
        self.padding(15).frame(maxWidth: .infinity, alignment: .leading)
            .background(Color(uiColor: .secondarySystemGroupedBackground),
                        in: RoundedRectangle(cornerRadius: 19, style: .continuous))
    }
}

private struct LabBrowser: View {
    @EnvironmentObject private var store: WCLabStore
    @Binding var scope: LabScope
    @State private var query = ""
    @State private var category = ""
    @State private var detail: LabExperiment?
    @State private var pending: LabExperiment?
    @AppStorage("ui.confirmCaution") private var confirm = true

    private var matches: [LabExperiment] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        return store.experiments.filter { f in
            guard category.isEmpty || f.category == category else { return false }
            guard scope.accepts(f, store.keyValues) else { return false }
            return text.isEmpty || f.localizedTitle.localizedCaseInsensitiveContains(text)
                || (f.localizedDesc ?? "").localizedCaseInsensitiveContains(text)
                || f.keys.contains { $0.key.localizedCaseInsensitiveContains(text) }
        }
    }
    private func row(_ f: LabExperiment) -> some View {
        let inverse = LabScope.inverse.accepts(f, store.keyValues)
        let caution = LabScope.caution.accepts(f, store.keyValues)
        let matched = LabScope.enabled.accepts(f, store.keyValues)
        return VStack(alignment: .leading, spacing: 7) {
            Toggle(isOn: Binding(get: { matched }, set: { on in
                if on && caution && confirm { pending = f }
                else { store.setExperiment(f, enabled: on) }
            })) {
                Text(f.localizedTitle).font(.headline)
            }
            .disabled(LabScope.enabled.accepts(f, store.plan.original))
            HStack {
                if inverse { Text("反向 · 开启值 0").foregroundStyle(.purple) }
                if caution { Text("建议保留").foregroundStyle(.red) }
                if LabScope.test.accepts(f, store.keyValues) { Text("待验证").foregroundStyle(.orange) }
                Spacer()
                Button("查看详情") { detail = f }.buttonStyle(.borderless)
            }.font(.caption.weight(.medium))
            if let note = f.localizedDesc { Text(note).font(.footnote).foregroundStyle(.secondary) }
            ForEach(f.keys, id: \.key) { pair in
                VStack(alignment: .leading, spacing: 3) {
                    Text(pair.key).font(.caption.monospaced()).textSelection(.enabled)
                    Text("当前 \(store.keyValues[pair.key] ?? "未提供")  ·  目标 \(pair.value)").font(.caption)
                }.foregroundStyle(.secondary)
            }
        }.padding(.vertical, 5)
    }
    var body: some View {
        let items = matches
        List {
            Section {
                LabPills(selected: scope) { scope = $0 }
                Picker("模块", selection: $category) {
                    Text("全部模块").tag("")
                    ForEach(store.categories) { c in Text(c.localizedTitle).tag(c.id) }
                }
                Button("重置筛选") { query = ""; category = ""; scope = .all }
            } footer: {
                Text("按整组键值精确匹配，已匹配的导入项仅可查看。关闭开关恢复预览原值，不改动微信。")
            }
            Section("\(items.count) 项结果") {
                if items.isEmpty { Text("未找到符合条件的实验").foregroundStyle(.secondary) }
                ForEach(items) { f in row(f) }
            }
        }
        .navigationTitle("实验库")
        .searchable(text: $query, placement: .navigationBarDrawer(displayMode: .always), prompt: "功能、说明或 Key")
        .sheet(item: $detail) { item in ExperimentDetailSheet(experiment: item).environmentObject(store) }
        .alert(item: $pending) { item in
            Alert(title: Text(item.localizedTitle), message: Text(item.localizedDesc ?? "确认将此项加入方案？"),
                  primaryButton: .cancel(Text("取消")),
                  secondaryButton: .destructive(Text("加入预览")) {
                      
                      store.setExperiment(item, enabled: true)
                  })
        }
    }
}

private extension ContentView {
    func openLibrary(_ scope: LabScope) {
        labScope = scope
        browserReset = UUID()
        selectedTab = 4
    }
    func metric(_ value: String, _ title: String) -> some View {
        VStack(spacing: 4) {
            Text(value).font(.subheadline.bold()).lineLimit(1).minimumScaleFactor(0.65)
            Text(title).font(.caption).foregroundStyle(.secondary)
        }.frame(maxWidth: .infinity)
    }
    func symbolTile(_ icon: String, _ color: Color) -> some View {
        Image(systemName: icon).font(.title3.bold()).foregroundStyle(color)
            .frame(width: 42, height: 42)
            .background(color.opacity(0.12), in: RoundedRectangle(cornerRadius: 12))
    }
    func tile(_ name: String, _ subtitle: String, _ icon: String, _ color: Color) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            HStack {
                symbolTile(icon, color)
                Spacer()
                Image(systemName: "chevron.right").font(.footnote.bold()).foregroundStyle(.tertiary)
            }.padding(.bottom, 5)
            Text(name).font(.headline)
            Text(subtitle).font(.caption).foregroundStyle(.secondary).lineLimit(2)
        }.labPanel()
    }
    var home: some View {
        let n = store.experiments.filter { LabScope.enabled.accepts($0,store.keyValues) }.count
        return ScrollView {
            VStack(alignment:.leading,spacing:16) {
                VStack(alignment:.leading,spacing:14) {
                    HStack {
                        symbolTile("testtube.2", .green)
                        VStack(alignment:.leading) {
                            Text("微信实验").font(.headline)
                            Text("本地预览 · 未连接微信").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button("导入") { importing = true }.buttonStyle(.borderedProminent).buttonBorderShape(.capsule)
                    }
                    HStack {
                        metric("\(n)/\(store.experiments.count)","已匹配实验")
                        Divider()
                        metric(String(store.experiments.flatMap { $0.keys }.count),"清单键值")
                        Divider()
                        metric("8.0.81","微信版本")
                    }.fixedSize(horizontal:false,vertical:true).padding(.vertical,12)
                        .background(Color(uiColor:.tertiarySystemFill),in:RoundedRectangle(cornerRadius:12))
                    Divider()
                    Toggle("敏感项目开启前确认",isOn:$confirm)
                    Text("浏览和选择均在本机完成。已选项目可从键值页导出。").font(.footnote).foregroundStyle(.secondary)
                }.labPanel()
                VStack(spacing:14) {
                    Button { openLibrary(.all) } label: {
                        HStack {
                            symbolTile("testtube.2", .green)
                            VStack(alignment:.leading,spacing:4) {
                                Text("探索全部 \(store.experiments.count) 项实验").font(.headline)
                                Text("\(store.categories.count) 个模块 · 搜索与筛选").font(.caption).foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName:"arrow.right.circle.fill").foregroundStyle(.green)
                        }
                    }.buttonStyle(.plain)
                    LabPills(selected:nil) { openLibrary($0) }
                }.labPanel()
                Text("我的方案").font(.headline)
                LazyVGrid(columns:[GridItem(.flexible()),GridItem(.flexible())],spacing:10) {
                    Button { selectedTab = 1 } label: { tile("查看键值","已选 \(store.plan.selected.count) 项","slider.horizontal.3",.green) }
                    Button { openLibrary(.inverse) } label: { tile("反向开关","目标值为 0","arrow.left.arrow.right",.orange) }
                    Button { selectedTab = 2 } label: { tile("方案备份","已有 \(store.backups.count) 份","clock.arrow.circlepath",.blue) }
                    Button { openLibrary(.recent) } label: { tile("新见功能","按 8.0.81 筛选","sparkles",.purple) }
                }.buttonStyle(.plain)
            }.padding(15)
        }.background(Color(uiColor:.systemGroupedBackground)).navigationTitle("WCLab")
    }
}
