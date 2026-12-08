///
/// Generated file. Do not edit.
///
// coverage:ignore-file
// ignore_for_file: type=lint, unused_import
// dart format off

import 'package:flutter/widgets.dart';
import 'package:intl/intl.dart';
import 'package:slang/generated.dart';
import 'translations.g.dart';

// Path: <root>
class TranslationsZhHant extends Translations with BaseTranslations<AppLocale, Translations> {
	/// You can call this constructor and build your own translation instance of this locale.
	/// Constructing via the enum [AppLocale.build] is preferred.
	TranslationsZhHant({Map<String, Node>? overrides, PluralResolver? cardinalResolver, PluralResolver? ordinalResolver, TranslationMetadata<AppLocale, Translations>? meta})
		: assert(overrides == null, 'Set "translation_overrides: true" in order to enable this feature.'),
		  _meta = meta ?? TranslationMetadata(
		    locale: AppLocale.zhHant,
		    overrides: overrides ?? {},
		    cardinalResolver: cardinalResolver,
		    ordinalResolver: ordinalResolver,
		  ),
		  super(cardinalResolver: cardinalResolver, ordinalResolver: ordinalResolver) {
		_meta.setFlatMapFunction(_flatMapFunction);
	}

	/// Metadata for the translations of <zh-Hant>.
	final TranslationMetadata<AppLocale, Translations> _meta;
	@override TranslationMetadata<AppLocale, Translations> get $meta => _meta;

	/// Access flat map
	@override dynamic operator[](String key) => _meta.getTranslation(key) ?? super[key];

	late final TranslationsZhHant _root = this; // ignore: unused_field

	@override 
	TranslationsZhHant $copyWith({TranslationMetadata<AppLocale, Translations>? meta}) => TranslationsZhHant(meta: meta ?? this.$meta);

	// Translations
	@override late final Translations$common$zh_Hant common = Translations$common$zh_Hant.internal(_root);
	@override late final Translations$nav$zh_Hant nav = Translations$nav$zh_Hant.internal(_root);
	@override late final Translations$app$zh_Hant app = Translations$app$zh_Hant.internal(_root);
	@override late final Translations$library$zh_Hant library = Translations$library$zh_Hant.internal(_root);
	@override late final Translations$cast$zh_Hant cast = Translations$cast$zh_Hant.internal(_root);
	@override late final Translations$player$zh_Hant player = Translations$player$zh_Hant.internal(_root);
	@override late final Translations$queue$zh_Hant queue = Translations$queue$zh_Hant.internal(_root);
	@override late final Translations$search$zh_Hant search = Translations$search$zh_Hant.internal(_root);
	@override late final Translations$tags$zh_Hant tags = Translations$tags$zh_Hant.internal(_root);
	@override late final Translations$playlists$zh_Hant playlists = Translations$playlists$zh_Hant.internal(_root);
	@override late final Translations$songEditor$zh_Hant songEditor = Translations$songEditor$zh_Hant.internal(_root);
	@override late final Translations$settings$zh_Hant settings = Translations$settings$zh_Hant.internal(_root);
	@override late final Translations$libraryLocations$zh_Hant libraryLocations = Translations$libraryLocations$zh_Hant.internal(_root);
	@override late final Translations$locationSetup$zh_Hant locationSetup = Translations$locationSetup$zh_Hant.internal(_root);
	@override late final Translations$configMode$zh_Hant configMode = Translations$configMode$zh_Hant.internal(_root);
	@override late final Translations$onlineProviders$zh_Hant onlineProviders = Translations$onlineProviders$zh_Hant.internal(_root);
	@override late final Translations$display$zh_Hant display = Translations$display$zh_Hant.internal(_root);
	@override late final Translations$lyrics$zh_Hant lyrics = Translations$lyrics$zh_Hant.internal(_root);
	@override late final Translations$floatingLyrics$zh_Hant floatingLyrics = Translations$floatingLyrics$zh_Hant.internal(_root);
	@override late final Translations$songPicker$zh_Hant songPicker = Translations$songPicker$zh_Hant.internal(_root);
	@override late final Translations$videoRemoval$zh_Hant videoRemoval = Translations$videoRemoval$zh_Hant.internal(_root);
	@override late final Translations$debug$zh_Hant debug = Translations$debug$zh_Hant.internal(_root);
	@override late final Translations$dialogs$zh_Hant dialogs = Translations$dialogs$zh_Hant.internal(_root);
	@override late final Translations$configModeChange$zh_Hant configModeChange = Translations$configModeChange$zh_Hant.internal(_root);
	@override late final Translations$app_routes$zh_Hant app_routes = Translations$app_routes$zh_Hant.internal(_root);
	@override late final Translations$loading_indicator$zh_Hant loading_indicator = Translations$loading_indicator$zh_Hant.internal(_root);
	@override late final Translations$video_removal_prompt$zh_Hant video_removal_prompt = Translations$video_removal_prompt$zh_Hant.internal(_root);
	@override late final Translations$library_location_setup_dialog$zh_Hant library_location_setup_dialog = Translations$library_location_setup_dialog$zh_Hant.internal(_root);
	@override late final Translations$home_page$zh_Hant home_page = Translations$home_page$zh_Hant.internal(_root);
	@override late final Translations$song_unit_editor$zh_Hant song_unit_editor = Translations$song_unit_editor$zh_Hant.internal(_root);
	@override late final Translations$room$zh_Hant room = Translations$room$zh_Hant.internal(_root);
	@override late final Translations$export$zh_Hant export = Translations$export$zh_Hant.internal(_root);
	@override late final Translations$videoCache$zh_Hant videoCache = Translations$videoCache$zh_Hant.internal(_root);
}

// Path: common
class Translations$common$zh_Hant extends Translations$common$en {
	Translations$common$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get cancel => '取消';
	@override String get save => '儲存';
	@override String get delete => '刪除';
	@override String get add => '新增';
	@override String get edit => '編輯';
	@override String get rename => '重新命名';
	@override String get create => '建立';
	@override String get close => '關閉';
	@override String get retry => '重試';
	@override String get refresh => '重新整理';
	@override String get search => '搜尋';
	@override String get ok => '確定';
	@override String get yes => '是';
	@override String get no => '否';
	@override String get back => '返回';
	@override String get skip => '暫時略過';
	@override String get apply => '套用';
	@override String get remove => '移除';
	@override String get duplicate => '複製';
	@override String get export => '匯出';
	@override String get import => '匯入';
	@override String get migrate => '遷移';
	@override String get reset => '重設';
	@override String get grant => '授權';
	@override String get enabled => '已啟用';
	@override String get disabled => '已停用';
	@override String get on => '開';
	@override String get off => '關';
	@override String get error => '錯誤';
	@override String get loading => '載入中...';
	@override String get songs => '首歌曲';
	@override String get selected => '已選取';
	@override String get items => '項';
	@override String get ms => '毫秒';
	@override String get dismiss => '關閉';
	@override String get extract => '擷取';
	@override String get extractingThumbnails => '正在擷取縮圖...';
	@override String get noThumbnailsAvailable => '沒有可用縮圖';
	@override String get displayVideoImage => '顯示（影片/圖片）';
	@override String get id => 'ID';
	@override String get url => 'URL';
	@override String get apiKey => 'API 金鑰';
	@override String get openParen => '(';
	@override String get closeParen => ')';
	@override String get routeNotFound => '未找到路由：{name}';
	@override String get noResultsEnterSearch => '未找到結果。請輸入搜尋詞並按搜尋。';
	@override String get artistLabel => '藝人：';
	@override String get albumLabel => '專輯：';
	@override String get platformLabel => '平台：';
	@override String get percentage => '{percentage}%';
	@override String get testConnection => '測試連接';
	@override String get failedToRename => '重命名失敗：{error}';
	@override String get continueText => '繼續';
	@override String get artist => '藝人';
	@override String get album => '專輯';
	@override String get platform => '平台';
	@override String get addImage => '新增圖片';
	@override String get shuffle => '隨機排序';
	@override String get alreadyInPlaylist => '已在播放清單中';
	@override String get createAndAdd => '建立並加入';
}

// Path: nav
class Translations$nav$zh_Hant extends Translations$nav$en {
	Translations$nav$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get home => '主頁';
	@override String get library => '音樂庫';
	@override String get playlists => '播放清單';
	@override String get tags => '標籤';
	@override String get settings => '設定';
}

// Path: app
class Translations$app$zh_Hant extends Translations$app$en {
	Translations$app$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get name => '珠鏈';
}

// Path: library
class Translations$library$zh_Hant extends Translations$library$en {
	Translations$library$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '音樂庫';
	@override String get loading => '正在載入音樂庫...';
	@override String get searchHint => '搜尋音樂庫...';
	@override String get noLocations => '未設定音樂庫位置';
	@override String get allLocations => '所有位置';
	@override String get filterByLocation => '依音樂庫位置篩選';
	@override String get listView => '清單檢視';
	@override String get gridView => '格狀檢視';
	@override String get noItems => '音樂庫為空';
	@override String get noResults => '找不到歌曲';
	@override String get tryDifferentSearch => '請嘗試其他搜尋詞';
	@override String get audioOnly => '僅音訊';
	@override String get noSong => '無歌曲';
	@override late final Translations$library$actions$zh_Hant actions = Translations$library$actions$zh_Hant.internal(_root);
	@override String get processing => '處理中...';
	@override String get exportedTo => '已匯出到 {path}';
	@override String get importComplete => '匯入完成';
	@override String get imported => '已匯入：{count}';
	@override String get skippedDuplicates => '已略過（重複）：{count}';
	@override String get importMore => '... 還有 {count} 項';
	@override String get promotedToSongUnit => '已將 "{name}" 提升為歌曲單元';
	@override String get deleteItemsConfirm => '確定要刪除 {count} 項嗎？';
	@override String get deletedItems => '已刪除 {count} 項';
	@override String get addedItemsToQueue => '已將 {count} 項加入佇列';
	@override String get noTemporaryEntriesSelected => '未選取臨時項目';
	@override String get addSongsToPlaylistTitle => '將 {count} 首歌曲加入播放清單';
	@override String get noPlaylistsCreateFirst => '尚無播放清單。請先建立一個。';
	@override String get sectionMetadata => '元數據';
	@override String get sectionSources => '源';
	@override String get sectionTags => '標籤';
	@override String get errorLoadingLibrary => '載入音樂庫出錯';
	@override String get deleteSongUnit => '刪除歌曲單元';
	@override String get alsoDeleteConfigFile => '同時刪除設定檔';
	@override String get configFileNote => '刪除 beadline-*.json 檔案。原始檔案不受影響。';
	@override String get deleteOriginalAfterMerge => '合併後刪除原始歌曲單元';
	@override String get selectedCount => '{count} 已選取';
	@override String get alreadyInPlaylist => '已在播放清單中';
	@override String get createAndAdd => '建立並加入';
	@override String get promoted => '已將 "{displayName}" 提升為歌曲單元';
}

// Path: cast
class Translations$cast$zh_Hant extends Translations$cast$en {
	Translations$cast$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get cast => '投放';
	@override String get castToTv => '投放至電視';
	@override String get casting => '正在投放';
	@override String get hostCasting => '房主正在投放';
	@override String get connecting => '連線中…';
	@override String get connected => '已連線';
	@override String get loadingMedia => '正在載入媒體…';
	@override String get playing => '播放中';
	@override String get paused => '已暫停';
	@override String get buffering => '緩衝中…';
	@override String get error => '錯誤';
	@override String get idle => '閒置';
	@override String get searchingForDevices => '正在搜尋裝置…';
	@override String get noDevicesFound => '找不到投放裝置。請確認電視/Chromecast 與裝置連線至相同 Wi-Fi 網路，然後重試。';
	@override String get searchAgain => '重新搜尋';
	@override String get disconnect => '中斷連線';
	@override String get mute => '靜音';
	@override String get manualAddress => '電視位址（未搜到時）';
	@override String get manualConnect => '直接連線';
	@override String get smoothSwitch => '無縫切換來源';
	@override String get smoothSwitchHint => '先播完上一個來源已緩衝的內容，再用新來源繼續合成——電視不重新載入。畫面尺寸或幀率不同時自動改為重新載入。';
	@override String get smoothSongSwitch => '跨歌曲也無縫切換';
	@override String get smoothSongSwitchHint => '先播完上一首已緩衝的內容，再用同一路流接著播下一首。電視上的歌名和封面會停留在上一首，直到下次重新載入。';
	@override String get notificationTitle => '正在投屏';
	@override String get notificationText => '正在背景維持電視畫面';
	@override String get notificationChannel => '投屏';
	@override String get notificationChannelDescription => '在背景保持投屏執行';
}

// Path: player
class Translations$player$zh_Hant extends Translations$player$en {
	Translations$player$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get noSongPlaying => '未在播放';
	@override String get playerSettings => '播放設定';
	@override String get source => '源';
	@override String get display => '畫面';
	@override String get audio => '音訊';
	@override String get playback => '播放';
	@override String get lyrics => '歌詞';
	@override String get fullscreen => '全螢幕';
	@override String get exitFullscreen => '退出全螢幕 (ESC)';
	@override String get volume => '音量';
	@override String get selectSources => '選擇源';
	@override String get play => '播放';
	@override String get pause => '暫停';
	@override String get next => '下一首';
	@override late final Translations$player$displayMode$zh_Hant displayMode = Translations$player$displayMode$zh_Hant.internal(_root);
	@override late final Translations$player$audioMode$zh_Hant audioMode = Translations$player$audioMode$zh_Hant.internal(_root);
	@override late final Translations$player$playbackMode$zh_Hant playbackMode = Translations$player$playbackMode$zh_Hant.internal(_root);
	@override late final Translations$player$lyricsMode$zh_Hant lyricsMode = Translations$player$lyricsMode$zh_Hant.internal(_root);
}

// Path: queue
class Translations$queue$zh_Hant extends Translations$queue$en {
	Translations$queue$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '佇列';
	@override String get removeDuplicates => '移除重複';
	@override String get shuffle => '隨機排序';
	@override String get removeAfterPlayOn => '播完移除：開';
	@override String get removeAfterPlayOff => '播完移除：關';
	@override String get clearQueue => '清空佇列';
	@override String get removedDuplicates => '已移除 {count} 個重複項目';
	@override String get noDuplicates => '未發現重複項目';
	@override String get manageQueues => '切換佇列';
	@override String get queues => '佇列';
	@override String get queueContent => '佇列內容';
	@override String get backToQueues => '返回佇列清單';
	@override String get createQueue => '新建佇列';
	@override String get queueName => '佇列名稱';
	@override String get enterQueueName => '輸入佇列名稱';
	@override String get renameQueue => '重新命名佇列';
	@override String get enterNewName => '輸入新名稱';
	@override String get deleteQueue => '刪除佇列';
	@override String get deleteQueueConfirm => '確定要刪除';
	@override String get deleteQueueWillRemove => '這將從此佇列中移除';
	@override String get deleteQueueFromQueue => '首歌曲';
	@override String get switchToQueue => '切換到此佇列';
	@override String get empty => '佇列為空';
	@override String get songs => '{count} 首歌曲';
	@override String get actions => '佇列操作';
	@override String get collapse => '折疊';
	@override String get expand => '展開';
	@override String get groupActions => '分組操作';
}

// Path: search
class Translations$search$zh_Hant extends Translations$search$en {
	Translations$search$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '搜尋';
	@override String get songUnits => '歌曲單元';
	@override String get sources => '源';
	@override String get hint => '搜尋...';
	@override String get textMode => '文字模式';
	@override String get queryBuilder => '條件建構器';
	@override String get tag => '標籤';
	@override String get tagExample => '例：artist:value';
	@override String get range => '範圍';
	@override String get rangeExample => '例：time:[2020-2024]';
	@override String get searching => '搜尋中...';
	@override String get searchError => '搜尋發生錯誤';
	@override String get noSongUnitsFound => '找不到歌曲單元';
	@override String get loadMore => '載入更多';
	@override String get play => '播放';
	@override String get addToQueue => '加入佇列';
	@override String get all => '全部';
	@override String get local => '本機';
	@override String get online => '線上';
	@override String get searchingSources => '正在搜尋源...';
	@override String get noOnlineSources => '找不到線上源';
	@override String get noLocalSources => '找不到本機源';
	@override String get noSources => '找不到源';
	@override String get addToSongUnit => '加入歌曲單元';
	@override String get or => '或';
	@override String get not => '非';
	@override String get addedToQueue => '已將"{title}"加入佇列';
	@override String get addSource => '加入源：{title}';
}

// Path: tags
class Translations$tags$zh_Hant extends Translations$tags$en {
	Translations$tags$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '標籤';
	@override String get noTags => '尚無標籤';
	@override String get noTagsHint => '建立標籤來整理你的音樂';
	@override String get loadError => '載入標籤失敗';
	@override String get createTag => '建立標籤';
	@override String get createChildTag => '建立子標籤';
	@override String get tagName => '標籤名稱';
	@override String get addAlias => '新增別名';
	@override String get addAliasFor => '為以下標籤新增別名';
	@override String get aliasName => '別名';
	@override String get enterAlias => '輸入別名';
	@override String get addChildTag => '新增子標籤';
	@override String get deleteTag => '刪除標籤';
	@override String get deleteTagTitle => '刪除標籤？';
	@override String get deleteTagConfirm => '此操作無法復原';
	@override String get deleteTagHasChildren => '此標籤有子標籤，它們將成為根標籤。';
	@override String get deleteTagAliases => '別名也將被刪除。';
	@override String get deletedTag => '已刪除標籤';
	@override String get removeFromSong => '從此歌曲移除標籤';
	@override String get removeAll => '全部移除';
	@override String get viewSongUnits => '檢視歌曲單元';
	@override String get item => '項';
	@override String get items => '項';
	@override String get songUnit => '個歌曲單元';
	@override String get songUnits => '個歌曲單元';
	@override String get lockedCollection => '已鎖定的集合';
	@override String get collection => '集合';
	@override String get locked => '已鎖定';
}

// Path: playlists
class Translations$playlists$zh_Hant extends Translations$playlists$en {
	Translations$playlists$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '播放清單';
	@override String get noPlaylists => '尚無播放清單';
	@override String get noPlaylistsHint => '右鍵或長按以建立播放清單';
	@override String get selectPlaylist => '選擇播放清單以檢視內容';
	@override String get createPlaylist => '建立播放清單';
	@override String get addSongs => '新增歌曲';
	@override String get createGroup => '建立群組';
	@override String get moveToGroup => '移動到群組';
	@override String get addCollectionRef => '新增合集參照';
	@override String get renamePlaylist => '重新命名播放清單';
	@override String get deletePlaylist => '刪除播放清單';
	@override String get deletePlaylistConfirm => '確定要刪除';
	@override String get deletePlaylistNote => '歌曲不會被刪除，僅刪除此播放清單';
	@override String get createGroupTitle => '建立群組';
	@override String get createGroupHint => '建立一個群組';
	@override String get groupName => '群組名稱';
	@override String get enterGroupName => '輸入群組名稱';
	@override String get addCollectionRefTitle => '新增合集參照';
	@override String get noOtherCollections => '沒有其他可用合集';
	@override String get addReferenceTo => '新增參照到';
	@override String get lock => '鎖定';
	@override String get unlock => '解鎖';
	@override String get viewContent => '檢視內容';
	@override String get toggleSelectionMode => '切換選擇模式';
	@override String get noGroupsAvailable => '沒有可用的群組。請先建立一個群組。';
	@override String get song => '首歌曲';
	@override String get songs => '首歌曲';
	@override String get locked => '已鎖定';
	@override String get clearSelection => '清除選擇';
	@override String get selected => '已選擇';
	@override String get removeFromGroup => '從群組中移除';
	@override String get alreadyInPlaylist => '已在播放清單中';
	@override String get addedToPlaylist => '已加入 "{name}"';
	@override String get createdPlaylistAndAdded => '已建立播放清單 "{name}" 並加入歌曲';
	@override String get createAndAdd => '建立並加入';
	@override String get songCount => '{count} 首歌曲';
	@override String get noSongsInGroup => '此群組中沒有歌曲';
	@override String get dropHere => '拖放到此處';
	@override String get groupCreated => '已建立群組 "{name}"';
	@override String get failedToCreateGroup => '建立群組失敗：{error}';
}

// Path: songEditor
class Translations$songEditor$zh_Hant extends Translations$songEditor$en {
	Translations$songEditor$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get titleEdit => '編輯歌曲單元';
	@override String get titleNew => '新建歌曲單元';
	@override String get reloadMetadata => '從源重新載入中繼資料';
	@override String get writeMetadata => '將中繼資料寫入源';
	@override String get sources => '源';
	@override String get display => '畫面';
	@override String get audio => '音訊';
	@override String get accompaniment => '伴奏';
	@override String get lyricsLabel => '歌詞';
	@override String get noDisplaySources => '無畫面源';
	@override String get noAudioSources => '無音訊源';
	@override String get noAccompanimentSources => '無伴奏源';
	@override String get noLyricsSources => '無歌詞源';
	@override String get addDisplaySource => '新增畫面源';
	@override String get addAudioSource => '新增音訊源';
	@override String get addAccompanimentSource => '新增伴奏源';
	@override String get addLyricsSource => '新增歌詞源';
	@override String get editDisplayName => '編輯顯示名稱';
	@override String get setOffset => '設定偏移';
	@override String get setOffsetTitle => '設定偏移量';
	@override String get offsetHint => '與音訊對齊的毫秒偏移量';
	@override String get offsetNote => '正值 = 延遲，負值 = 提前';
	@override String get offsetLabel => '偏移量（毫秒）';
	@override String get editDisplayNameTitle => '編輯顯示名稱';
	@override String get originalName => '原始';
	@override String get displayNameLabel => '顯示名稱';
	@override String get displayNameHint => '留空則使用原始名稱';
	@override String get addSource => '新增源';
	@override String get localFile => '本機檔案';
	@override String get enterUrl => '輸入 URL';
	@override String get urlLabel => 'URL';
	@override String get urlHint => 'https://...';
	@override String get selectSong => '選擇歌曲';
	@override String get selectSongs => '選擇歌曲';
	@override String get addSongs => '新增歌曲';
	@override String get artist => '藝人';
	@override String get thumbnail => '縮圖';
	@override String get addImage => '新增圖片';
	@override String get selectThumbnails => '選擇 ({count})';
	@override String get selectThumbnailTitle => '選擇縮圖';
	@override String get errorAddingCustomThumbnail => '新增自訂縮圖時發生錯誤：{error}';
	@override String get audioExtracted => '從 {name} 擷取的音訊軌道';
	@override String get noAudioFound => '在 {name} 中找不到音訊軌道';
	@override String get autoDiscovered => '自動發現：{types}';
	@override String get chooseMetadataValues => '為每個元數據欄位選擇值：';
	@override String get builtInTagsMetadata => '內建標籤（元數據）';
	@override String get userTags => '使用者標籤';
	@override String get noUserTags => '尚無使用者標籤。請在標籤管理中建立。';
	@override String get tagNameName => '名稱';
	@override String get tagNameAlbum => '專輯';
	@override String get tagNameTime => '年份';
	@override String get aliasHintTitle => '標題';
	@override String get addImageOrExtract => '新增圖片或從音訊檔案擷取';
	@override String get thumbnailsAvailable => '有 {count} 個縮圖可用';
	@override String get removeFromCollection => '從集合中移除';
	@override String get metadataWriteNotImplemented => '元數據寫入功能尚未實作，需要外部函式庫支援。';
	@override String get linkedVideoFrom => '來自：{name}';
	@override String get offsetDisplay => '偏移：{value}';
	@override String get searchOnlineSources => '搜尋線上來源';
	@override String get providerLabel => '提供者';
	@override String get sourceTypeLabel => '來源類型';
	@override String get searchQueryLabel => '搜尋關鍵字';
	@override String get durationDisplay => '時長：{value}';
	@override String get addToSongUnit => '新增至曲目單元';
	@override String get cannotSaveInPlaceNoLocations => '就地模式下無法儲存曲目單元，請先在設定中配置至少一個音樂庫位置。';
	@override String get failedToLoadUrl => '無法從 URL 載入媒體，URL 可能無效或無法連線。';
	@override String get urlNotDirectMedia => '警告：URL 似乎不是直接媒體檔案。請使用音訊/視訊檔案的直接連結（如 .mp3、.mp4），而非網頁連結。';
	@override String get noAudioSourcesForMetadata => '沒有可擷取元數據的音訊來源';
	@override String get cannotExtractFromApi => '無法從 API 來源擷取元數據';
	@override String get metadataReloaded => '元數據已重新載入';
	@override String get addedSource => '已新增 {title}';
}

// Path: settings
class Translations$settings$zh_Hant extends Translations$settings$en {
	Translations$settings$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '設定';
	@override String get user => '使用者';
	@override String get username => '使用者名稱';
	@override String get appearance => '外觀';
	@override String get theme => '主題';
	@override String get themeSystem => '跟隨系統';
	@override String get themeLight => '淺色';
	@override String get themeDark => '深色';
	@override String get accentColor => '強調色';
	@override String get accentColorHint => '自訂應用程式顏色';
	@override String get language => '語言';
	@override String get languageSystemDefault => '跟隨系統';
	@override String get languageSelectorTitle => '選擇語言';
	@override String get languageSelectorSubtitle => '選擇您偏好的應用程式語言';
	@override String get languageSelectorHint => '您可以稍後在設定中更改語言';
	@override String get languageSelectorContinue => '繼續';
	@override String get playback => '播放';
	@override String get lyricsMode => '歌詞模式';
	@override String get thumbnailBgLibrary => '音樂庫使用縮圖背景';
	@override String get thumbnailBgLibraryHint => '在音樂庫檢視中將縮圖用作背景';
	@override String get thumbnailBgQueue => '佇列使用縮圖背景';
	@override String get thumbnailBgQueueHint => '在佇列中將縮圖用作背景';
	@override String get storage => '儲存';
	@override String get configMode => '設定模式';
	@override String get configModeCentralized => '集中儲存';
	@override String get configModeInPlace => '就地儲存';
	@override String get libraryLocations => '音樂庫位置';
	@override String get libraryLocationsHint => '管理音樂檔案的儲存位置';
	@override String get metadataWriteback => '中繼資料回寫';
	@override String get metadataWritebackHint => '將標籤變更同步到原始檔案';
	@override String get autoDiscoverAudio => '自動探索音訊檔案';
	@override String get autoDiscoverAudioHint => '自動從音樂庫位置新增音訊檔案';
	@override String get debug => '除錯';
	@override String get audioEntriesDebug => '音訊項目除錯';
	@override String get audioEntriesDebugHint => '檢視已探索的音訊項目';
	@override String get rescanAudio => '重新掃描音訊檔案';
	@override String get rescanAudioHint => '清除並重新探索所有音訊檔案（含更新的中繼資料）';
	@override String get about => '關於';
	@override String get version => '版本';
	@override String get license => '授權條款';
	@override String get licenseValue => 'GNU Affero 通用公共授權條款 v3.0 (AGPL-3.0)';
	@override String get thirdPartyNotices => '第三方聲明';
	@override String get thirdPartyNoticesValue => 'None';
	@override String get thirdPartyNoticesDialogTitle => '第三方軟體';
	@override String get thirdPartyNoticesBody => '本應用不包含需要單獨聲明的第三方庫。';
	@override String get thirdPartyNoticesLink => '開啟 GPL-3.0 授權文本';
	@override String get resetFactory => '恢復原廠設定';
	@override String get resetFactoryHint => '將所有設定重設為預設值';
	@override String get system => '系統';
	@override String get resetFactoryTitle => '恢復原廠設定？';
	@override String get resetFactoryBody => '這將把應用程式完全重設為初始狀態';
	@override String get resetFactoryItems => '所有設定和偏好\n歌曲單元庫和標籤\n播放清單、佇列和群組\n播放狀態';
	@override String get resetFactoryNote => '磁碟上的實際音樂檔案不會被刪除';
	@override String get resetFactoryRestart => '重設後應用程式將重新啟動';
	@override String get resetEverything => '全部重設';
	@override String get rescanTitle => '重新掃描音訊檔案';
	@override String get rescanBody => '這將清除所有已探索的音訊項目並重新掃描音樂庫位置';
	@override String get rescanNote => '大型音樂庫可能需要幾分鐘。是否繼續？';
	@override String get rescan => '重新掃描';
	@override String get migratingConfig => '正在遷移設定';
	@override String get migratingEntryPoints => '正在遷移進入點檔案...';
	@override String get scanningForSongUnits => '正在掃描歌曲單元...';
	@override String get storagePermissionTitle => '需要儲存權限';
	@override String get storagePermissionBody => '珠鏈需要存取你的音樂檔案以探索和播放音訊';
	@override String get storagePermissionNote => '請在下一個對話框中授予儲存權限，或前往系統設定手動開啟';
	@override String get openSettings => '開啟設定';
	@override String get foundAudioFiles => '找到 {count} 個音訊檔案';
	@override String get errorScanning => '掃描發生錯誤：{error}';
	@override String get audioEntriesCleared => '音訊項目已清除';
	@override String get errorClearingAudio => '清除音訊項目發生錯誤：{error}';
	@override String get audioRescanSuccess => '音訊檔案重新掃描成功';
	@override String get errorRescanning => '重新掃描發生錯誤：{error}';
	@override String get testingConnection => '正在測試連線...';
	@override String get connectionSuccess => '連線成功！';
	@override String get connectionFailed => '連線失敗';
	@override String get onlineProviders => '線上源提供者';
	@override String get openConfigDir => '開啟設定目錄';
	@override String get openConfigDirDesc => '檢視設定與快取檔案';
	@override String get openThumbnailCache => '開啟縮圖快取';
	@override String get openThumbnailCacheDesc => '檢視快取的專輯封面';
}

// Path: libraryLocations
class Translations$libraryLocations$zh_Hant extends Translations$libraryLocations$en {
	Translations$libraryLocations$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '音樂庫位置';
	@override String get selectLocation => '選擇音樂庫位置';
	@override String get nameLocation => '為此位置命名';
	@override String get enterLocationName => '輸入此位置的名稱';
	@override String get locationAdded => '音樂庫位置已新增';
	@override String get discoveredImported => '已探索並匯入 {count} 個歌曲單元';
	@override String get switchToInPlace => '切換到就地儲存';
	@override String get switchToCentralized => '切換到集中儲存';
	@override String get migrateToInPlaceBody => '這將把所有進入點檔案從集中儲存移動到 {path}，與音訊源放在一起';
	@override String get migrateToCentralizedBody => '這將把所有進入點檔案從 {path} 移動到集中儲存';
	@override String get switchedToInPlace => '已切換到就地儲存模式';
	@override String get switchedToCentralized => '已切換到集中儲存模式';
	@override String get migrationFailed => '遷移失敗';
	@override String get migrationError => '遷移發生錯誤：{error}';
	@override String get renameLocation => '重新命名位置';
	@override String get nameLabel => '名稱';
	@override String get removeLocation => '移除音樂庫位置';
	@override String get removeLocationConfirm => '確定要移除 "{name}"？';
	@override String get removeLocationNote => '從此位置探索的歌曲單元和音訊項目將從音樂庫中移除。磁碟上的檔案不會被刪除。';
	@override String get removed => '已移除 "{name}"';
	@override String get failedToRemove => '移除失敗：{error}';
	@override String get isNowDefault => '現在是預設位置';
	@override String get failedToSetDefault => '設定預設位置失敗：{error}';
	@override String get accessible => '可存取';
	@override String get inaccessible => '無法存取';
	@override String get inPlace => '就地儲存';
	@override String get centralized => '集中儲存';
	@override String get setAsDefault => '設為預設';
}

// Path: locationSetup
class Translations$locationSetup$zh_Hant extends Translations$locationSetup$en {
	Translations$locationSetup$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '設定音樂庫位置';
	@override String get description => '新增存放音樂檔案的資料夾。珠鏈將自動掃描這些位置並監控變更。';
	@override String get storagePermissionRequired => '需要儲存權限';
	@override String get selectedLocations => '已選位置';
	@override String get addLocation => '新增音樂庫位置';
	@override String get firstLocationNote => '第一個位置將作為新歌曲單元的預設位置';
}

// Path: configMode
class Translations$configMode$zh_Hant extends Translations$configMode$en {
	Translations$configMode$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '歡迎使用珠鏈';
	@override String get subtitle => '選擇音樂庫設定的儲存方式';
	@override String get centralizedTitle => '集中儲存';
	@override String get centralizedDesc => '將所有設定儲存在應用程式資料目錄中';
	@override String get centralizedPros => '資料集中管理\n易於備份和還原\n標準應用程式行為';
	@override String get centralizedCons => '跨裝置可攜性較差\n共享需手動匯出';
	@override String get inPlaceTitle => '就地儲存';
	@override String get inPlaceDesc => '將歌曲單元中繼資料與音樂檔案存放在一起';
	@override String get inPlacePros => '跨裝置可攜\n自動探索歌曲單元\n中繼資料與檔案同在';
	@override String get inPlaceCons => '會在音樂資料夾中建立 beadline-*.json 檔案\n需要設定儲存位置';
	@override String get changeNote => '你可以稍後在 設定 > 儲存 中變更此設定';
}

// Path: onlineProviders
class Translations$onlineProviders$zh_Hant extends Translations$onlineProviders$en {
	Translations$onlineProviders$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '線上源提供者';
	@override String get noProviders => '未設定提供者';
	@override String get noProvidersHint => '新增提供者以搜尋線上源';
	@override String get addProvider => '新增提供者';
	@override String get editProvider => '編輯提供者';
	@override String get providerIdLabel => '提供者 ID';
	@override String get providerIdHint => 'bilibili、netease 等';
	@override String get displayNameLabel => '顯示名稱';
	@override String get displayNameHint => '嗶哩嗶哩、網易雲音樂等';
	@override String get baseUrlLabel => '基礎 URL';
	@override String get baseUrlHint => 'http://localhost:3000';
	@override String get apiKeyOptional => 'API 金鑰（選填）';
	@override String get apiKeyHint => '不需要則留空';
	@override String get timeoutLabel => '逾時（秒）';
	@override String get timeoutDefault => '10';
	@override String get timeoutError => '逾時必須為正數';
}

// Path: display
class Translations$display$zh_Hant extends Translations$display$en {
	Translations$display$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get noSource => '無畫面源';
	@override String get imageOnlyMode => '僅圖像模式 — 視訊已隱藏';
	@override String get loading => '載入中：{name}';
	@override String get failedToLoad => '載入失敗：{name}';
}

// Path: lyrics
class Translations$lyrics$zh_Hant extends Translations$lyrics$en {
	Translations$lyrics$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get noLyrics => '尚無歌詞';
}

// Path: floatingLyrics
class Translations$floatingLyrics$zh_Hant extends Translations$floatingLyrics$en {
	Translations$floatingLyrics$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get noLyrics => '尚無歌詞';
}

// Path: songPicker
class Translations$songPicker$zh_Hant extends Translations$songPicker$en {
	Translations$songPicker$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get selectSongs => '選擇歌曲';
	@override String get selectSong => '選擇歌曲';
	@override String get searchHint => '搜尋歌曲...';
	@override String get noSongsFound => '找不到歌曲';
	@override String get noSongsInLibrary => '音樂庫中沒有歌曲';
	@override String get addSongs => '新增歌曲';
}

// Path: videoRemoval
class Translations$videoRemoval$zh_Hant extends Translations$videoRemoval$en {
	Translations$videoRemoval$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '移除畫面源';
	@override String get message => '畫面源"{videoName}"包含已擷取的音訊源"{audioName}"。是否也要刪除音訊源？';
	@override String get cancel => '取消';
	@override String get keepAudio => '保留音訊';
	@override String get removeBoth => '全部刪除';
}

// Path: debug
class Translations$debug$zh_Hant extends Translations$debug$en {
	Translations$debug$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get audioEntriesTitle => '音訊條目除錯';
	@override String get temporarySongUnitsFound => '找到臨時歌曲單元：{count}';
	@override String get refresh => '重新整理';
	@override String get temporarySongUnits => '臨時歌曲單元';
	@override String get close => '關閉';
	@override String get showEntries => '顯示條目';
}

// Path: dialogs
class Translations$dialogs$zh_Hant extends Translations$dialogs$en {
	Translations$dialogs$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get confirmModeChange => '確認模式更改';
	@override String get changeMode => '更改模式';
	@override String get discoveringAudioFiles => '正在探索音訊檔案';
	@override String get rescanningAudioFiles => '正在重新掃描音訊檔案';
	@override String get noLibraryLocationsConfigured => '未設定音樂庫位置';
	@override String get errorLoadingLocations => '載入位置出錯';
	@override String get kDefault => '預設';
	@override String get addLocationToStoreMusic => '新增位置以儲存音樂庫';
	@override String get noLocationsTitle => '未設定音樂庫位置';
	@override String get noLocationsMessage => '新增位置以儲存音樂庫';
	@override String get addNestedGroup => '新增巢狀群組';
	@override String get removeGroup => '移除群組';
	@override String get removeGroupQuestion => '如何移除 "{groupName}"？';
	@override String get ungroupKeepSongs => '取消群組（保留歌曲）';
	@override String get removeAll => '全部移除';
	@override String get renameGroup => '重新命名群組';
	@override String get createNestedGroup => '建立巢狀群組';
	@override String get createGroup => '建立群組';
	@override String get selectThumbnail => '選擇縮圖';
	@override String get errorAddingCustomThumbnail => '新增自訂縮圖時發生錯誤：{error}';
	@override String get noResultsEnterSearch => '未找到結果。請輸入搜尋詞並按搜尋。';
	@override String get editProvider => '編輯';
	@override String get deleteProvider => '刪除';
	@override String get providerId => 'ID: {providerId}';
	@override String get providerUrl => 'URL: {baseUrl}';
	@override String get providerApiKey => 'API 金鑰：•••••••- ';
	@override String get deleteSongUnit => '刪除歌曲單元';
	@override String get alsoDeleteConfigFile => '同時刪除設定檔';
	@override String get configFileNote => '刪除 beadline-*.json 檔案。原始檔案不受影響。';
	@override String get deleteOriginalAfterMerge => '合併後刪除原始歌曲單元';
	@override String get deleteItemsConfirm => '確定要刪除 {count} 項嗎？';
	@override String get deletedItems => '已刪除 {count} 項';
	@override String get importComplete => '匯入完成';
	@override String get imported => '已匯入：{count}';
	@override String get skippedDuplicates => '已略過（重複）：{count}';
	@override String get importMore => '... 還有 {count} 項';
	@override String get promotedToSongUnit => '已將 "{name}" 提升為歌曲單元';
	@override String get exportedTo => '已匯出到 {path}';
	@override String get promoted => '已將 "{displayName}" 提升為歌曲單元';
	@override String get resetFailed => '重設失敗：{error}';
	@override String get confirmTitle => '確認模式更改';
	@override String get changeModeButton => '更改模式';
	@override String get migratingConfig => '正在遷移設定';
	@override String get migratingEntryPoints => '正在遷移進入點檔案...';
	@override String get scanningForSongUnits => '正在掃描歌曲單元...';
	@override String get errorScanning => '掃描發生錯誤：{error}';
	@override String get errorClearingAudio => '清除音訊項目發生錯誤：{error}';
	@override String get errorRescanning => '重新掃描發生錯誤：{error}';
	@override String get failedToRename => '重命名失敗：{error}';
	@override String get failedToRemove => '移除失敗：{error}';
	@override String get failedToSetDefault => '設定預設失敗：{error}';
	@override String get migrationError => '遷移發生錯誤：{error}';
	@override late final Translations$dialogs$home$zh_Hant home = Translations$dialogs$home$zh_Hant.internal(_root);
	@override late final Translations$dialogs$progressDialogs$zh_Hant progressDialogs = Translations$dialogs$progressDialogs$zh_Hant.internal(_root);
	@override late final Translations$dialogs$libraryLocationsError$zh_Hant libraryLocationsError = Translations$dialogs$libraryLocationsError$zh_Hant.internal(_root);
}

// Path: configModeChange
class Translations$configModeChange$zh_Hant extends Translations$configModeChange$en {
	Translations$configModeChange$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '確認模式更改';
	@override String get description => '更改設定模式將遷移進入點檔案。這可能需要一些時間。';
	@override String get inPlaceDescription => '這將在音樂檔案旁邊建立 beadline-*.json 檔案。你的音樂庫將可以在不同裝置間攜帶。';
	@override String get centralizedDescription => '這將把進入點檔案移動到應用程式資料目錄。你的音樂庫將不再可攜帶。';
	@override String get changeMode => '更改模式';
}

// Path: app_routes
class Translations$app_routes$zh_Hant extends Translations$app_routes$en {
	Translations$app_routes$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get routeNotFound => '未找到路由：{name}';
}

// Path: loading_indicator
class Translations$loading_indicator$zh_Hant extends Translations$loading_indicator$en {
	Translations$loading_indicator$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get percentage => '{percentage}%';
}

// Path: video_removal_prompt
class Translations$video_removal_prompt$zh_Hant extends Translations$video_removal_prompt$en {
	Translations$video_removal_prompt$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '移除畫面源';
	@override String get message => '畫面源"{videoName}"包含已擷取的音訊源"{audioName}"。是否也要刪除音訊源？';
	@override String get keepAudio => '保留音訊';
	@override String get removeBoth => '全部刪除';
}

// Path: library_location_setup_dialog
class Translations$library_location_setup_dialog$zh_Hant extends Translations$library_location_setup_dialog$en {
	Translations$library_location_setup_dialog$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '選擇音樂庫位置';
}

// Path: home_page
class Translations$home_page$zh_Hant extends Translations$home_page$en {
	Translations$home_page$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get renameGroup => '重新命名群組';
}

// Path: song_unit_editor
class Translations$song_unit_editor$zh_Hant extends Translations$song_unit_editor$en {
	Translations$song_unit_editor$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get addedToSources => '已將 {title} 加入到源';
	@override String get aliasHint => 'title';
}

// Path: room
class Translations$room$zh_Hant extends Translations$room$en {
	Translations$room$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '房間';
	@override String get roomSettings => '房間設定';
	@override String get roomPlaylistsEmpty => '主機尚未分享任何播放清單';
	@override String get roomPlaylistEmpty => '此播放清單中沒有歌曲';
	@override String get providedBy => '由 {name} 提供';
	@override String get addPlaylistToQueue => '將播放清單加入佇列';
	@override String get guestLibraries => '訪客曲庫';
	@override String get guestLibrariesDesc => '允許訪客將他們本地的歌曲和播放清單分享到此房間。';
	@override String get guestPolicyDisabled => '停用';
	@override String get guestPolicyEnabled => '對所有訪客啟用';
	@override String get guestPolicyCustom => '自訂（依訪客選擇）';
	@override String get guestPolicyCustomDesc => '在參與者清單中為單一訪客啟用。';
	@override String get permProvideLibrary => '分享其曲庫';
	@override String get permProvideLibraryDesc => '允許此訪客分享歌曲和播放清單';
	@override String get shareMyLibrary => '將此曲庫分享到房間';
	@override String get shareSongs => '分享歌曲';
	@override String get sharePlaylists => '分享播放清單';
	@override String get sharingLibraryStatus => '已分享 {songs} 首歌曲和 {playlists} 個播放清單';
	@override String get notSharingLibrary => '未分享你的曲庫';
	@override String get sharedRoom => '共享房間';
	@override String get myRoom => '我的房間';
	@override String get renameRoom => '重新命名房間';
	@override String get renameRoomHint => '為此房間輸入新名稱';
	@override String get roomRenamed => '房間已重新命名';
	@override String get localPrivate => '本地（私有）';
	@override String get sharingOnLan => '正在區域網路共享';
	@override String get connectedAsParticipant => '已作為參與者連線';
	@override String get shareThisRoom => '共享此房間';
	@override String get roomIsSharedOnLan => '房間已在區域網路共享';
	@override String get allowOthersToJoin => '允許他人加入';
	@override String get viewHostSettings => '檢視主機房間設定';
	@override String get settingsSubtitle => '設定播放、權限等';
	@override String get participants => '參與者';
	@override String get participantsCount => '{count} 人已連線';
	@override String get joinRoom => '加入房間';
	@override String get currentlyConnectedLeave => '已連線 — 離開後加入另一個';
	@override String get connectLan => '連線到區域網路上的另一個房間';
	@override String get shareUrl => '將此URL分享給其他人';
	@override String get roleHost => '主機';
	@override String get roleGuest => '訪客';
	@override String get playbackSection => '播放';
	@override String get playbackManaged => '播放設定由房間主機管理。';
	@override String get lyricsMode => '歌詞模式';
	@override String get displayMode => '顯示模式';
	@override String get lyricsProgressDesc => '模擬每個字的填充進度';
	@override String get countdownDotSize => '倒計時圓點大小';
	@override String get countdownDotSizeDesc => '倒計時指示器圓點的直徑（像素）';
	@override String get lyricFont => '歌詞字體';
	@override String get lyricFontDesc => '螢幕與投屏畫面中歌詞使用的字體';
	@override String get countdownThreshold => '圓點觸發閾值';
	@override String get countdownThresholdDesc => '歌詞之間最小間隔（秒）以顯示倒計時圓點';
	@override String get countdownDisplaySeconds => '倒計時顯示時長';
	@override String get countdownDisplaySecondsDesc => '下一句歌詞前顯示多少秒的倒計時';
	@override String get nextLyricPreviewThreshold => '下一句歌詞預覽閾值';
	@override String get nextLyricPreviewThresholdDesc => '歌詞間隔超過此值時顯示下一句歌詞預覽（秒）';
	@override String get lyricFadeDelay => '歌詞淡出延遲';
	@override String get lyricFadeDelayDesc => '已完成的歌詞行保持可見的秒數';
	@override String get skipIntro => '跳過前奏';
	@override String get skipIntroDesc => '播放時跳過前奏間奏';
	@override String get skipBridge => '跳過間奏';
	@override String get skipBridgeDesc => '播放時跳過間奏部分';
	@override String get skipOutro => '跳過尾奏';
	@override String get skipOutroDesc => '播放時跳過尾奏間奏';
	@override String get breakKeepBeginning => '間奏保留開頭';
	@override String get breakKeepBeginningDesc => '間奏跳轉前播放的秒數';
	@override String get breakKeepEnd => '間奏保留結尾';
	@override String get breakKeepEndDesc => '跳轉到間奏結束前的秒數';
	@override String get deviceRouting => '裝置播放路由';
	@override String get playbackOn => '播放裝置';
	@override String get routingHostOnly => '僅主機';
	@override String get routingAll => '所有參與者';
	@override String get routingCustom => '自訂裝置';
	@override String get defaultPermissions => '預設參與者權限';
	@override String get permAddToQueue => '加入佇列';
	@override String get permAddToQueueDesc => '允許參與者將歌曲加入佇列';
	@override String get permViewLibrary => '檢視曲庫';
	@override String get permViewLibraryDesc => '允許參與者瀏覽您的曲庫';
	@override String get permViewPlaylists => '檢視播放清單';
	@override String get permViewPlaylistsDesc => '允許參與者瀏覽您的播放清單';
	@override String get permControlPlayback => '控制播放';
	@override String get permControlPlaybackDesc => '允許播放/暫停控制';
	@override String get permSkip => '略過曲目';
	@override String get permSkipDesc => '允許略過上一首/下一首';
	@override String get permSeek => '拖曳進度';
	@override String get permSeekDesc => '允許在曲目內拖曳進度';
	@override String get manualConnection => '手動連線';
	@override String get serverUrl => '伺服器URL';
	@override String get enterAccessCode => '輸入訪問密碼';
	@override String get accessCode => '訪問密碼';
	@override String get accessCodeHint => '未設定密碼時留空';
	@override String get incorrectPassword => '訪問密碼錯誤，請向房主確認密碼。';
	@override String get roomRequiresCode => '該房間需要訪問密碼';
	@override String get accessCodeNotSet => '未設定密碼，任何人可加入';
	@override String get accessCodeSet => '加入需要輸入密碼';
	@override String get accessCodeSetAction => '設定';
	@override String get accessCodeChange => '修改';
	@override String get accessCodeClear => '清除密碼';
	@override String get accessCodeSaved => '訪問密碼已儲存';
	@override String get accessCodeCleared => '訪問密碼已清除';
	@override String get connect => '連線';
	@override String get connecting => '正在連線...';
	@override String get nearbyRooms => '附近的房間';
	@override String get lanDiscovery => '區域網路發現';
	@override String get refresh => '重新整理';
	@override String get noNearbyRooms => '未找到附近的房間。\n請確保其他裝置正在共享其房間。';
	@override String get scanQr => '掃描QR碼';
	@override String get scanQrDesc => '請主機顯示其房間QR碼';
	@override String get leaveRoom => '離開房間';
	@override String get connectedTo => '已連線到 {name}';
	@override String get connectedToDesc => '您目前是此房間的參與者。';
	@override String get permissions => '權限';
	@override String get hostFullPerm => '主機擁有完整權限。';
	@override String get skipDisabled => '主機已停用略過';
	@override String get playbackDisabled => '主機已停用播放控制';
	@override String get addDisabled => '主機已停用將歌曲加入佇列。';
	@override String get addHostOnly => '只能將主機媒體庫中的歌曲加入房間佇列。';
	@override String get playlistsRestricted => '主機已限制播放清單存取。';
	@override String get openLocation => '開啟位置';
	@override String get castSection => '投放';
	@override String get castMediaPort => '媒體伺服器連接埠';
	@override String get castMediaPortAutomatic => '自動（暫時連接埠）';
	@override String get castMediaPortPinned => '固定為連接埠 {port}';
	@override String get castMediaPortHint => '1024–65535';
	@override String get castMediaPortHelp => '除非防火牆阻擋電視取得媒體，否則保持自動。固定到防火牆放行的連接埠，並在防火牆中放行該連接埠的入站連線。';
	@override String get castMediaPortInvalid => '請輸入 1 到 65535 之間的連接埠號';
	@override String get castMediaPortSaved => '媒體連接埠已儲存 — 下次投放生效';
}

// Path: export
class Translations$export$zh_Hant extends Translations$export$en {
	Translations$export$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '匯出影片';
	@override String get resolution => '解析度';
	@override String get quality => '畫質';
	@override String get sourceSize => '原始';
	@override String get encoder => '編碼方式';
	@override String get encoderAuto => '自動（有 GPU 時優先）';
	@override String get encoderSoftware => '軟體';
	@override String get encoderHardware => '硬體（失敗即報錯）';
	@override String get previewHint => '點擊「產生預覽」查看成品';
	@override String get renderPreview => '產生預覽';
	@override String get renderingPreview => '正在產生預覽…';
	@override String get export => '匯出';
	@override String get exporting => '正在匯出…';
	@override String get cancel => '取消';
	@override String get save => '儲存到…';
	@override String get savedTo => '已儲存';
	@override String get failed => '匯出失敗';
	@override String get noLocalSource => '這首歌沒有可匯出的本機影片來源。';
	@override String get noLyrics => '這首歌沒有可燒錄的歌詞。';
	@override String get lyricsOff => '歌詞顯示已關閉。';
	@override String get noFont => '缺少歌詞字體。';
	@override String get prepareFailed => '無法準備這首歌用於匯出。';
	@override String get videoSource => '影片來源';
	@override String get audioSource => '音訊來源';
	@override String get lyricSource => '歌詞來源';
	@override String get originalAudio => '原聲（影片音軌）';
	@override String get saveToCache => '存入影片快取';
	@override String get cacheThisSong => '快取這首歌';
	@override String get fromCache => '來自快取';
	@override String get codec => '編碼';
	@override String get codecAvc => 'AVC (H.264)';
	@override String get codecAv1 => 'AV1（即將支援）';
}

// Path: videoCache
class Translations$videoCache$zh_Hant extends Translations$videoCache$en {
	Translations$videoCache$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get title => '影片快取';
	@override String get enabled => '快取渲染影片';
	@override String get enabledHint => '在投放與匯出之間重複使用已燒錄歌詞的影片。';
	@override String get auto => '投放/匯出後自動快取';
	@override String get autoHint => '僅限只有一個本機畫面來源的歌曲。';
	@override String get preRenderNext => '投放時預先渲染後續歌曲';
	@override String get preRenderNextHint => '投放需要 CPU 時自動暫停。';
	@override String get preRenderPrefix => '預先渲染長度';
	@override String get maxSize => '快取上限';
	@override String get resolution => '快取解析度';
	@override String get codec => '編碼';
	@override String get unlimited => '不限';
	@override String get sourceSize => '原始尺寸';
	@override String get manage => '管理快取';
	@override String get used => '已用';
	@override String get items => '項';
	@override String get empty => '還沒有快取影片。';
	@override String get emptyHint => '投放或匯出帶歌詞的歌曲後即可快取。';
	@override String get clearAll => '全部清除';
	@override String get clearConfirm => '刪除所有快取影片？';
	@override String get delete => '刪除';
	@override String get cachedAt => '快取於';
	@override String get prefix => '預讀';
	@override String get partial => '部分';
	@override String get av1Soon => 'AV1（即將支援）';
}

// Path: library.actions
class Translations$library$actions$zh_Hant extends Translations$library$actions$en {
	Translations$library$actions$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get viewSongUnits => '檢視歌曲單元';
	@override String get convertToSongUnit => '轉換為歌曲單元';
	@override String get addToPlaylist => '加入播放清單';
	@override String get addToQueue => '加入佇列';
	@override String get promoteToSongUnits => '升級為完整歌曲單元';
	@override String get mergeSelected => '合併所選';
	@override String get exportSelected => '匯出所選';
	@override String get deleteSelected => '刪除所選';
	@override String get selectAll => '全選';
	@override String get addTagsToSelected => '新增標籤';
}

// Path: player.displayMode
class Translations$player$displayMode$zh_Hant extends Translations$player$displayMode$en {
	Translations$player$displayMode$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get label => '畫面模式';
	@override String get enabled => '啟用';
	@override String get imageOnly => '僅圖片';
	@override String get disabled => '停用';
	@override String get hidden => '隱藏';
}

// Path: player.audioMode
class Translations$player$audioMode$zh_Hant extends Translations$player$audioMode$en {
	Translations$player$audioMode$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get label => '音訊模式';
	@override String get original => '原聲';
	@override String get accompaniment => '伴奏';
}

// Path: player.playbackMode
class Translations$player$playbackMode$zh_Hant extends Translations$player$playbackMode$en {
	Translations$player$playbackMode$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get label => '播放模式';
	@override String get sequential => '循序播放';
	@override String get repeatOne => '單曲循環';
	@override String get repeatAll => '清單循環';
	@override String get random => '隨機播放';
}

// Path: player.lyricsMode
class Translations$player$lyricsMode$zh_Hant extends Translations$player$lyricsMode$en {
	Translations$player$lyricsMode$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get label => '歌詞模式';
	@override String get off => '關閉';
	@override String get screen => '螢幕顯示';
	@override String get floating => '浮動視窗';
	@override String get rolling => '捲動顯示';
}

// Path: dialogs.home
class Translations$dialogs$home$zh_Hant extends Translations$dialogs$home$en {
	Translations$dialogs$home$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get shuffle => '隨機排序';
	@override String get rename => '重新命名';
	@override String get addNestedGroup => '新增巢狀群組';
	@override String get remove => '移除';
	@override String get removeGroup => '移除群組';
	@override String get removeGroupQuestion => '如何移除 "{groupName}"？';
	@override String get ungroupKeepSongs => '取消群組（保留歌曲）';
	@override String get removeAll => '全部移除';
	@override String get renameGroup => '重新命名群組';
	@override String get createNestedGroup => '建立巢狀群組';
	@override String get create => '建立';
	@override String get createGroup => '建立群組';
}

// Path: dialogs.progressDialogs
class Translations$dialogs$progressDialogs$zh_Hant extends Translations$dialogs$progressDialogs$en {
	Translations$dialogs$progressDialogs$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get discovering => '正在探索音訊檔案';
	@override String get rescanning => '正在重新掃描音訊檔案';
}

// Path: dialogs.libraryLocationsError
class Translations$dialogs$libraryLocationsError$zh_Hant extends Translations$dialogs$libraryLocationsError$en {
	Translations$dialogs$libraryLocationsError$zh_Hant.internal(TranslationsZhHant root) : this._root = root, super.internal(root);

	final TranslationsZhHant _root; // ignore: unused_field

	// Translations
	@override String get noLocationsConfigured => '未設定音樂庫位置';
	@override String get errorLoading => '載入位置出錯';
	@override String get retry => '重試';
}

/// The flat map containing all translations for locale <zh-Hant>.
/// Only for edge cases! For simple maps, use the map function of this library.
///
/// The Dart AOT compiler has issues with very large switch statements,
/// so the map is split into smaller functions (512 entries each).
extension on TranslationsZhHant {
	dynamic _flatMapFunction(String path) {
		return switch (path) {
			'common.cancel' => '取消',
			'common.save' => '儲存',
			'common.delete' => '刪除',
			'common.add' => '新增',
			'common.edit' => '編輯',
			'common.rename' => '重新命名',
			'common.create' => '建立',
			'common.close' => '關閉',
			'common.retry' => '重試',
			'common.refresh' => '重新整理',
			'common.search' => '搜尋',
			'common.ok' => '確定',
			'common.yes' => '是',
			'common.no' => '否',
			'common.back' => '返回',
			'common.skip' => '暫時略過',
			'common.apply' => '套用',
			'common.remove' => '移除',
			'common.duplicate' => '複製',
			'common.export' => '匯出',
			'common.import' => '匯入',
			'common.migrate' => '遷移',
			'common.reset' => '重設',
			'common.grant' => '授權',
			'common.enabled' => '已啟用',
			'common.disabled' => '已停用',
			'common.on' => '開',
			'common.off' => '關',
			'common.error' => '錯誤',
			'common.loading' => '載入中...',
			'common.songs' => '首歌曲',
			'common.selected' => '已選取',
			'common.items' => '項',
			'common.ms' => '毫秒',
			'common.dismiss' => '關閉',
			'common.extract' => '擷取',
			'common.extractingThumbnails' => '正在擷取縮圖...',
			'common.noThumbnailsAvailable' => '沒有可用縮圖',
			'common.displayVideoImage' => '顯示（影片/圖片）',
			'common.id' => 'ID',
			'common.url' => 'URL',
			'common.apiKey' => 'API 金鑰',
			'common.openParen' => '(',
			'common.closeParen' => ')',
			'common.routeNotFound' => '未找到路由：{name}',
			'common.noResultsEnterSearch' => '未找到結果。請輸入搜尋詞並按搜尋。',
			'common.artistLabel' => '藝人：',
			'common.albumLabel' => '專輯：',
			'common.platformLabel' => '平台：',
			'common.percentage' => '{percentage}%',
			'common.testConnection' => '測試連接',
			'common.failedToRename' => '重命名失敗：{error}',
			'common.continueText' => '繼續',
			'common.artist' => '藝人',
			'common.album' => '專輯',
			'common.platform' => '平台',
			'common.addImage' => '新增圖片',
			'common.shuffle' => '隨機排序',
			'common.alreadyInPlaylist' => '已在播放清單中',
			'common.createAndAdd' => '建立並加入',
			'nav.home' => '主頁',
			'nav.library' => '音樂庫',
			'nav.playlists' => '播放清單',
			'nav.tags' => '標籤',
			'nav.settings' => '設定',
			'app.name' => '珠鏈',
			'library.title' => '音樂庫',
			'library.loading' => '正在載入音樂庫...',
			'library.searchHint' => '搜尋音樂庫...',
			'library.noLocations' => '未設定音樂庫位置',
			'library.allLocations' => '所有位置',
			'library.filterByLocation' => '依音樂庫位置篩選',
			'library.listView' => '清單檢視',
			'library.gridView' => '格狀檢視',
			'library.noItems' => '音樂庫為空',
			'library.noResults' => '找不到歌曲',
			'library.tryDifferentSearch' => '請嘗試其他搜尋詞',
			'library.audioOnly' => '僅音訊',
			'library.noSong' => '無歌曲',
			'library.actions.viewSongUnits' => '檢視歌曲單元',
			'library.actions.convertToSongUnit' => '轉換為歌曲單元',
			'library.actions.addToPlaylist' => '加入播放清單',
			'library.actions.addToQueue' => '加入佇列',
			'library.actions.promoteToSongUnits' => '升級為完整歌曲單元',
			'library.actions.mergeSelected' => '合併所選',
			'library.actions.exportSelected' => '匯出所選',
			'library.actions.deleteSelected' => '刪除所選',
			'library.actions.selectAll' => '全選',
			'library.actions.addTagsToSelected' => '新增標籤',
			'library.processing' => '處理中...',
			'library.exportedTo' => '已匯出到 {path}',
			'library.importComplete' => '匯入完成',
			'library.imported' => '已匯入：{count}',
			'library.skippedDuplicates' => '已略過（重複）：{count}',
			'library.importMore' => '... 還有 {count} 項',
			'library.promotedToSongUnit' => '已將 "{name}" 提升為歌曲單元',
			'library.deleteItemsConfirm' => '確定要刪除 {count} 項嗎？',
			'library.deletedItems' => '已刪除 {count} 項',
			'library.addedItemsToQueue' => '已將 {count} 項加入佇列',
			'library.noTemporaryEntriesSelected' => '未選取臨時項目',
			'library.addSongsToPlaylistTitle' => '將 {count} 首歌曲加入播放清單',
			'library.noPlaylistsCreateFirst' => '尚無播放清單。請先建立一個。',
			'library.sectionMetadata' => '元數據',
			'library.sectionSources' => '源',
			'library.sectionTags' => '標籤',
			'library.errorLoadingLibrary' => '載入音樂庫出錯',
			'library.deleteSongUnit' => '刪除歌曲單元',
			'library.alsoDeleteConfigFile' => '同時刪除設定檔',
			'library.configFileNote' => '刪除 beadline-*.json 檔案。原始檔案不受影響。',
			'library.deleteOriginalAfterMerge' => '合併後刪除原始歌曲單元',
			'library.selectedCount' => '{count} 已選取',
			'library.alreadyInPlaylist' => '已在播放清單中',
			'library.createAndAdd' => '建立並加入',
			'library.promoted' => '已將 "{displayName}" 提升為歌曲單元',
			'cast.cast' => '投放',
			'cast.castToTv' => '投放至電視',
			'cast.casting' => '正在投放',
			'cast.hostCasting' => '房主正在投放',
			'cast.connecting' => '連線中…',
			'cast.connected' => '已連線',
			'cast.loadingMedia' => '正在載入媒體…',
			'cast.playing' => '播放中',
			'cast.paused' => '已暫停',
			'cast.buffering' => '緩衝中…',
			'cast.error' => '錯誤',
			'cast.idle' => '閒置',
			'cast.searchingForDevices' => '正在搜尋裝置…',
			'cast.noDevicesFound' => '找不到投放裝置。請確認電視/Chromecast 與裝置連線至相同 Wi-Fi 網路，然後重試。',
			'cast.searchAgain' => '重新搜尋',
			'cast.disconnect' => '中斷連線',
			'cast.mute' => '靜音',
			'cast.manualAddress' => '電視位址（未搜到時）',
			'cast.manualConnect' => '直接連線',
			'cast.smoothSwitch' => '無縫切換來源',
			'cast.smoothSwitchHint' => '先播完上一個來源已緩衝的內容，再用新來源繼續合成——電視不重新載入。畫面尺寸或幀率不同時自動改為重新載入。',
			'cast.smoothSongSwitch' => '跨歌曲也無縫切換',
			'cast.smoothSongSwitchHint' => '先播完上一首已緩衝的內容，再用同一路流接著播下一首。電視上的歌名和封面會停留在上一首，直到下次重新載入。',
			'cast.notificationTitle' => '正在投屏',
			'cast.notificationText' => '正在背景維持電視畫面',
			'cast.notificationChannel' => '投屏',
			'cast.notificationChannelDescription' => '在背景保持投屏執行',
			'player.noSongPlaying' => '未在播放',
			'player.playerSettings' => '播放設定',
			'player.source' => '源',
			'player.display' => '畫面',
			'player.audio' => '音訊',
			'player.playback' => '播放',
			'player.lyrics' => '歌詞',
			'player.fullscreen' => '全螢幕',
			'player.exitFullscreen' => '退出全螢幕 (ESC)',
			'player.volume' => '音量',
			'player.selectSources' => '選擇源',
			'player.play' => '播放',
			'player.pause' => '暫停',
			'player.next' => '下一首',
			'player.displayMode.label' => '畫面模式',
			'player.displayMode.enabled' => '啟用',
			'player.displayMode.imageOnly' => '僅圖片',
			'player.displayMode.disabled' => '停用',
			'player.displayMode.hidden' => '隱藏',
			'player.audioMode.label' => '音訊模式',
			'player.audioMode.original' => '原聲',
			'player.audioMode.accompaniment' => '伴奏',
			'player.playbackMode.label' => '播放模式',
			'player.playbackMode.sequential' => '循序播放',
			'player.playbackMode.repeatOne' => '單曲循環',
			'player.playbackMode.repeatAll' => '清單循環',
			'player.playbackMode.random' => '隨機播放',
			'player.lyricsMode.label' => '歌詞模式',
			'player.lyricsMode.off' => '關閉',
			'player.lyricsMode.screen' => '螢幕顯示',
			'player.lyricsMode.floating' => '浮動視窗',
			'player.lyricsMode.rolling' => '捲動顯示',
			'queue.title' => '佇列',
			'queue.removeDuplicates' => '移除重複',
			'queue.shuffle' => '隨機排序',
			'queue.removeAfterPlayOn' => '播完移除：開',
			'queue.removeAfterPlayOff' => '播完移除：關',
			'queue.clearQueue' => '清空佇列',
			'queue.removedDuplicates' => '已移除 {count} 個重複項目',
			'queue.noDuplicates' => '未發現重複項目',
			'queue.manageQueues' => '切換佇列',
			'queue.queues' => '佇列',
			'queue.queueContent' => '佇列內容',
			'queue.backToQueues' => '返回佇列清單',
			'queue.createQueue' => '新建佇列',
			'queue.queueName' => '佇列名稱',
			'queue.enterQueueName' => '輸入佇列名稱',
			'queue.renameQueue' => '重新命名佇列',
			'queue.enterNewName' => '輸入新名稱',
			'queue.deleteQueue' => '刪除佇列',
			'queue.deleteQueueConfirm' => '確定要刪除',
			'queue.deleteQueueWillRemove' => '這將從此佇列中移除',
			'queue.deleteQueueFromQueue' => '首歌曲',
			'queue.switchToQueue' => '切換到此佇列',
			'queue.empty' => '佇列為空',
			'queue.songs' => '{count} 首歌曲',
			'queue.actions' => '佇列操作',
			'queue.collapse' => '折疊',
			'queue.expand' => '展開',
			'queue.groupActions' => '分組操作',
			'search.title' => '搜尋',
			'search.songUnits' => '歌曲單元',
			'search.sources' => '源',
			'search.hint' => '搜尋...',
			'search.textMode' => '文字模式',
			'search.queryBuilder' => '條件建構器',
			'search.tag' => '標籤',
			'search.tagExample' => '例：artist:value',
			'search.range' => '範圍',
			'search.rangeExample' => '例：time:[2020-2024]',
			'search.searching' => '搜尋中...',
			'search.searchError' => '搜尋發生錯誤',
			'search.noSongUnitsFound' => '找不到歌曲單元',
			'search.loadMore' => '載入更多',
			'search.play' => '播放',
			'search.addToQueue' => '加入佇列',
			'search.all' => '全部',
			'search.local' => '本機',
			'search.online' => '線上',
			'search.searchingSources' => '正在搜尋源...',
			'search.noOnlineSources' => '找不到線上源',
			'search.noLocalSources' => '找不到本機源',
			'search.noSources' => '找不到源',
			'search.addToSongUnit' => '加入歌曲單元',
			'search.or' => '或',
			'search.not' => '非',
			'search.addedToQueue' => '已將"{title}"加入佇列',
			'search.addSource' => '加入源：{title}',
			'tags.title' => '標籤',
			'tags.noTags' => '尚無標籤',
			'tags.noTagsHint' => '建立標籤來整理你的音樂',
			'tags.loadError' => '載入標籤失敗',
			'tags.createTag' => '建立標籤',
			'tags.createChildTag' => '建立子標籤',
			'tags.tagName' => '標籤名稱',
			'tags.addAlias' => '新增別名',
			'tags.addAliasFor' => '為以下標籤新增別名',
			'tags.aliasName' => '別名',
			'tags.enterAlias' => '輸入別名',
			'tags.addChildTag' => '新增子標籤',
			'tags.deleteTag' => '刪除標籤',
			'tags.deleteTagTitle' => '刪除標籤？',
			'tags.deleteTagConfirm' => '此操作無法復原',
			'tags.deleteTagHasChildren' => '此標籤有子標籤，它們將成為根標籤。',
			'tags.deleteTagAliases' => '別名也將被刪除。',
			'tags.deletedTag' => '已刪除標籤',
			'tags.removeFromSong' => '從此歌曲移除標籤',
			'tags.removeAll' => '全部移除',
			'tags.viewSongUnits' => '檢視歌曲單元',
			'tags.item' => '項',
			'tags.items' => '項',
			'tags.songUnit' => '個歌曲單元',
			'tags.songUnits' => '個歌曲單元',
			'tags.lockedCollection' => '已鎖定的集合',
			'tags.collection' => '集合',
			'tags.locked' => '已鎖定',
			'playlists.title' => '播放清單',
			'playlists.noPlaylists' => '尚無播放清單',
			'playlists.noPlaylistsHint' => '右鍵或長按以建立播放清單',
			'playlists.selectPlaylist' => '選擇播放清單以檢視內容',
			'playlists.createPlaylist' => '建立播放清單',
			'playlists.addSongs' => '新增歌曲',
			'playlists.createGroup' => '建立群組',
			'playlists.moveToGroup' => '移動到群組',
			'playlists.addCollectionRef' => '新增合集參照',
			'playlists.renamePlaylist' => '重新命名播放清單',
			'playlists.deletePlaylist' => '刪除播放清單',
			'playlists.deletePlaylistConfirm' => '確定要刪除',
			'playlists.deletePlaylistNote' => '歌曲不會被刪除，僅刪除此播放清單',
			'playlists.createGroupTitle' => '建立群組',
			'playlists.createGroupHint' => '建立一個群組',
			'playlists.groupName' => '群組名稱',
			'playlists.enterGroupName' => '輸入群組名稱',
			'playlists.addCollectionRefTitle' => '新增合集參照',
			'playlists.noOtherCollections' => '沒有其他可用合集',
			'playlists.addReferenceTo' => '新增參照到',
			'playlists.lock' => '鎖定',
			'playlists.unlock' => '解鎖',
			'playlists.viewContent' => '檢視內容',
			'playlists.toggleSelectionMode' => '切換選擇模式',
			'playlists.noGroupsAvailable' => '沒有可用的群組。請先建立一個群組。',
			'playlists.song' => '首歌曲',
			'playlists.songs' => '首歌曲',
			'playlists.locked' => '已鎖定',
			'playlists.clearSelection' => '清除選擇',
			'playlists.selected' => '已選擇',
			'playlists.removeFromGroup' => '從群組中移除',
			'playlists.alreadyInPlaylist' => '已在播放清單中',
			'playlists.addedToPlaylist' => '已加入 "{name}"',
			'playlists.createdPlaylistAndAdded' => '已建立播放清單 "{name}" 並加入歌曲',
			'playlists.createAndAdd' => '建立並加入',
			'playlists.songCount' => '{count} 首歌曲',
			'playlists.noSongsInGroup' => '此群組中沒有歌曲',
			'playlists.dropHere' => '拖放到此處',
			'playlists.groupCreated' => '已建立群組 "{name}"',
			'playlists.failedToCreateGroup' => '建立群組失敗：{error}',
			'songEditor.titleEdit' => '編輯歌曲單元',
			'songEditor.titleNew' => '新建歌曲單元',
			'songEditor.reloadMetadata' => '從源重新載入中繼資料',
			'songEditor.writeMetadata' => '將中繼資料寫入源',
			'songEditor.sources' => '源',
			'songEditor.display' => '畫面',
			'songEditor.audio' => '音訊',
			'songEditor.accompaniment' => '伴奏',
			'songEditor.lyricsLabel' => '歌詞',
			'songEditor.noDisplaySources' => '無畫面源',
			'songEditor.noAudioSources' => '無音訊源',
			'songEditor.noAccompanimentSources' => '無伴奏源',
			'songEditor.noLyricsSources' => '無歌詞源',
			'songEditor.addDisplaySource' => '新增畫面源',
			'songEditor.addAudioSource' => '新增音訊源',
			'songEditor.addAccompanimentSource' => '新增伴奏源',
			'songEditor.addLyricsSource' => '新增歌詞源',
			'songEditor.editDisplayName' => '編輯顯示名稱',
			'songEditor.setOffset' => '設定偏移',
			'songEditor.setOffsetTitle' => '設定偏移量',
			'songEditor.offsetHint' => '與音訊對齊的毫秒偏移量',
			'songEditor.offsetNote' => '正值 = 延遲，負值 = 提前',
			'songEditor.offsetLabel' => '偏移量（毫秒）',
			'songEditor.editDisplayNameTitle' => '編輯顯示名稱',
			'songEditor.originalName' => '原始',
			'songEditor.displayNameLabel' => '顯示名稱',
			'songEditor.displayNameHint' => '留空則使用原始名稱',
			'songEditor.addSource' => '新增源',
			'songEditor.localFile' => '本機檔案',
			'songEditor.enterUrl' => '輸入 URL',
			'songEditor.urlLabel' => 'URL',
			'songEditor.urlHint' => 'https://...',
			'songEditor.selectSong' => '選擇歌曲',
			'songEditor.selectSongs' => '選擇歌曲',
			'songEditor.addSongs' => '新增歌曲',
			'songEditor.artist' => '藝人',
			'songEditor.thumbnail' => '縮圖',
			'songEditor.addImage' => '新增圖片',
			'songEditor.selectThumbnails' => '選擇 ({count})',
			'songEditor.selectThumbnailTitle' => '選擇縮圖',
			'songEditor.errorAddingCustomThumbnail' => '新增自訂縮圖時發生錯誤：{error}',
			'songEditor.audioExtracted' => '從 {name} 擷取的音訊軌道',
			'songEditor.noAudioFound' => '在 {name} 中找不到音訊軌道',
			'songEditor.autoDiscovered' => '自動發現：{types}',
			'songEditor.chooseMetadataValues' => '為每個元數據欄位選擇值：',
			'songEditor.builtInTagsMetadata' => '內建標籤（元數據）',
			'songEditor.userTags' => '使用者標籤',
			'songEditor.noUserTags' => '尚無使用者標籤。請在標籤管理中建立。',
			'songEditor.tagNameName' => '名稱',
			'songEditor.tagNameAlbum' => '專輯',
			'songEditor.tagNameTime' => '年份',
			'songEditor.aliasHintTitle' => '標題',
			'songEditor.addImageOrExtract' => '新增圖片或從音訊檔案擷取',
			'songEditor.thumbnailsAvailable' => '有 {count} 個縮圖可用',
			'songEditor.removeFromCollection' => '從集合中移除',
			'songEditor.metadataWriteNotImplemented' => '元數據寫入功能尚未實作，需要外部函式庫支援。',
			'songEditor.linkedVideoFrom' => '來自：{name}',
			'songEditor.offsetDisplay' => '偏移：{value}',
			'songEditor.searchOnlineSources' => '搜尋線上來源',
			'songEditor.providerLabel' => '提供者',
			'songEditor.sourceTypeLabel' => '來源類型',
			'songEditor.searchQueryLabel' => '搜尋關鍵字',
			'songEditor.durationDisplay' => '時長：{value}',
			'songEditor.addToSongUnit' => '新增至曲目單元',
			'songEditor.cannotSaveInPlaceNoLocations' => '就地模式下無法儲存曲目單元，請先在設定中配置至少一個音樂庫位置。',
			'songEditor.failedToLoadUrl' => '無法從 URL 載入媒體，URL 可能無效或無法連線。',
			'songEditor.urlNotDirectMedia' => '警告：URL 似乎不是直接媒體檔案。請使用音訊/視訊檔案的直接連結（如 .mp3、.mp4），而非網頁連結。',
			'songEditor.noAudioSourcesForMetadata' => '沒有可擷取元數據的音訊來源',
			'songEditor.cannotExtractFromApi' => '無法從 API 來源擷取元數據',
			'songEditor.metadataReloaded' => '元數據已重新載入',
			'songEditor.addedSource' => '已新增 {title}',
			'settings.title' => '設定',
			'settings.user' => '使用者',
			'settings.username' => '使用者名稱',
			'settings.appearance' => '外觀',
			'settings.theme' => '主題',
			'settings.themeSystem' => '跟隨系統',
			'settings.themeLight' => '淺色',
			'settings.themeDark' => '深色',
			'settings.accentColor' => '強調色',
			'settings.accentColorHint' => '自訂應用程式顏色',
			'settings.language' => '語言',
			'settings.languageSystemDefault' => '跟隨系統',
			'settings.languageSelectorTitle' => '選擇語言',
			'settings.languageSelectorSubtitle' => '選擇您偏好的應用程式語言',
			'settings.languageSelectorHint' => '您可以稍後在設定中更改語言',
			'settings.languageSelectorContinue' => '繼續',
			'settings.playback' => '播放',
			'settings.lyricsMode' => '歌詞模式',
			'settings.thumbnailBgLibrary' => '音樂庫使用縮圖背景',
			'settings.thumbnailBgLibraryHint' => '在音樂庫檢視中將縮圖用作背景',
			'settings.thumbnailBgQueue' => '佇列使用縮圖背景',
			'settings.thumbnailBgQueueHint' => '在佇列中將縮圖用作背景',
			'settings.storage' => '儲存',
			'settings.configMode' => '設定模式',
			'settings.configModeCentralized' => '集中儲存',
			'settings.configModeInPlace' => '就地儲存',
			'settings.libraryLocations' => '音樂庫位置',
			'settings.libraryLocationsHint' => '管理音樂檔案的儲存位置',
			'settings.metadataWriteback' => '中繼資料回寫',
			'settings.metadataWritebackHint' => '將標籤變更同步到原始檔案',
			'settings.autoDiscoverAudio' => '自動探索音訊檔案',
			'settings.autoDiscoverAudioHint' => '自動從音樂庫位置新增音訊檔案',
			'settings.debug' => '除錯',
			'settings.audioEntriesDebug' => '音訊項目除錯',
			'settings.audioEntriesDebugHint' => '檢視已探索的音訊項目',
			'settings.rescanAudio' => '重新掃描音訊檔案',
			'settings.rescanAudioHint' => '清除並重新探索所有音訊檔案（含更新的中繼資料）',
			'settings.about' => '關於',
			'settings.version' => '版本',
			'settings.license' => '授權條款',
			'settings.licenseValue' => 'GNU Affero 通用公共授權條款 v3.0 (AGPL-3.0)',
			'settings.thirdPartyNotices' => '第三方聲明',
			'settings.thirdPartyNoticesValue' => 'None',
			'settings.thirdPartyNoticesDialogTitle' => '第三方軟體',
			'settings.thirdPartyNoticesBody' => '本應用不包含需要單獨聲明的第三方庫。',
			'settings.thirdPartyNoticesLink' => '開啟 GPL-3.0 授權文本',
			'settings.resetFactory' => '恢復原廠設定',
			'settings.resetFactoryHint' => '將所有設定重設為預設值',
			'settings.system' => '系統',
			'settings.resetFactoryTitle' => '恢復原廠設定？',
			'settings.resetFactoryBody' => '這將把應用程式完全重設為初始狀態',
			'settings.resetFactoryItems' => '所有設定和偏好\n歌曲單元庫和標籤\n播放清單、佇列和群組\n播放狀態',
			'settings.resetFactoryNote' => '磁碟上的實際音樂檔案不會被刪除',
			'settings.resetFactoryRestart' => '重設後應用程式將重新啟動',
			'settings.resetEverything' => '全部重設',
			'settings.rescanTitle' => '重新掃描音訊檔案',
			'settings.rescanBody' => '這將清除所有已探索的音訊項目並重新掃描音樂庫位置',
			'settings.rescanNote' => '大型音樂庫可能需要幾分鐘。是否繼續？',
			'settings.rescan' => '重新掃描',
			'settings.migratingConfig' => '正在遷移設定',
			'settings.migratingEntryPoints' => '正在遷移進入點檔案...',
			'settings.scanningForSongUnits' => '正在掃描歌曲單元...',
			'settings.storagePermissionTitle' => '需要儲存權限',
			'settings.storagePermissionBody' => '珠鏈需要存取你的音樂檔案以探索和播放音訊',
			'settings.storagePermissionNote' => '請在下一個對話框中授予儲存權限，或前往系統設定手動開啟',
			'settings.openSettings' => '開啟設定',
			'settings.foundAudioFiles' => '找到 {count} 個音訊檔案',
			'settings.errorScanning' => '掃描發生錯誤：{error}',
			'settings.audioEntriesCleared' => '音訊項目已清除',
			'settings.errorClearingAudio' => '清除音訊項目發生錯誤：{error}',
			'settings.audioRescanSuccess' => '音訊檔案重新掃描成功',
			'settings.errorRescanning' => '重新掃描發生錯誤：{error}',
			'settings.testingConnection' => '正在測試連線...',
			'settings.connectionSuccess' => '連線成功！',
			'settings.connectionFailed' => '連線失敗',
			'settings.onlineProviders' => '線上源提供者',
			'settings.openConfigDir' => '開啟設定目錄',
			'settings.openConfigDirDesc' => '檢視設定與快取檔案',
			'settings.openThumbnailCache' => '開啟縮圖快取',
			'settings.openThumbnailCacheDesc' => '檢視快取的專輯封面',
			'libraryLocations.title' => '音樂庫位置',
			'libraryLocations.selectLocation' => '選擇音樂庫位置',
			'libraryLocations.nameLocation' => '為此位置命名',
			'libraryLocations.enterLocationName' => '輸入此位置的名稱',
			'libraryLocations.locationAdded' => '音樂庫位置已新增',
			'libraryLocations.discoveredImported' => '已探索並匯入 {count} 個歌曲單元',
			'libraryLocations.switchToInPlace' => '切換到就地儲存',
			'libraryLocations.switchToCentralized' => '切換到集中儲存',
			'libraryLocations.migrateToInPlaceBody' => '這將把所有進入點檔案從集中儲存移動到 {path}，與音訊源放在一起',
			'libraryLocations.migrateToCentralizedBody' => '這將把所有進入點檔案從 {path} 移動到集中儲存',
			'libraryLocations.switchedToInPlace' => '已切換到就地儲存模式',
			'libraryLocations.switchedToCentralized' => '已切換到集中儲存模式',
			'libraryLocations.migrationFailed' => '遷移失敗',
			'libraryLocations.migrationError' => '遷移發生錯誤：{error}',
			'libraryLocations.renameLocation' => '重新命名位置',
			'libraryLocations.nameLabel' => '名稱',
			'libraryLocations.removeLocation' => '移除音樂庫位置',
			'libraryLocations.removeLocationConfirm' => '確定要移除 "{name}"？',
			'libraryLocations.removeLocationNote' => '從此位置探索的歌曲單元和音訊項目將從音樂庫中移除。磁碟上的檔案不會被刪除。',
			'libraryLocations.removed' => '已移除 "{name}"',
			'libraryLocations.failedToRemove' => '移除失敗：{error}',
			'libraryLocations.isNowDefault' => '現在是預設位置',
			'libraryLocations.failedToSetDefault' => '設定預設位置失敗：{error}',
			'libraryLocations.accessible' => '可存取',
			'libraryLocations.inaccessible' => '無法存取',
			'libraryLocations.inPlace' => '就地儲存',
			'libraryLocations.centralized' => '集中儲存',
			'libraryLocations.setAsDefault' => '設為預設',
			'locationSetup.title' => '設定音樂庫位置',
			'locationSetup.description' => '新增存放音樂檔案的資料夾。珠鏈將自動掃描這些位置並監控變更。',
			'locationSetup.storagePermissionRequired' => '需要儲存權限',
			'locationSetup.selectedLocations' => '已選位置',
			'locationSetup.addLocation' => '新增音樂庫位置',
			'locationSetup.firstLocationNote' => '第一個位置將作為新歌曲單元的預設位置',
			'configMode.title' => '歡迎使用珠鏈',
			'configMode.subtitle' => '選擇音樂庫設定的儲存方式',
			'configMode.centralizedTitle' => '集中儲存',
			'configMode.centralizedDesc' => '將所有設定儲存在應用程式資料目錄中',
			'configMode.centralizedPros' => '資料集中管理\n易於備份和還原\n標準應用程式行為',
			'configMode.centralizedCons' => '跨裝置可攜性較差\n共享需手動匯出',
			'configMode.inPlaceTitle' => '就地儲存',
			'configMode.inPlaceDesc' => '將歌曲單元中繼資料與音樂檔案存放在一起',
			'configMode.inPlacePros' => '跨裝置可攜\n自動探索歌曲單元\n中繼資料與檔案同在',
			'configMode.inPlaceCons' => '會在音樂資料夾中建立 beadline-*.json 檔案\n需要設定儲存位置',
			'configMode.changeNote' => '你可以稍後在 設定 > 儲存 中變更此設定',
			'onlineProviders.title' => '線上源提供者',
			'onlineProviders.noProviders' => '未設定提供者',
			'onlineProviders.noProvidersHint' => '新增提供者以搜尋線上源',
			'onlineProviders.addProvider' => '新增提供者',
			'onlineProviders.editProvider' => '編輯提供者',
			'onlineProviders.providerIdLabel' => '提供者 ID',
			'onlineProviders.providerIdHint' => 'bilibili、netease 等',
			'onlineProviders.displayNameLabel' => '顯示名稱',
			'onlineProviders.displayNameHint' => '嗶哩嗶哩、網易雲音樂等',
			'onlineProviders.baseUrlLabel' => '基礎 URL',
			'onlineProviders.baseUrlHint' => 'http://localhost:3000',
			'onlineProviders.apiKeyOptional' => 'API 金鑰（選填）',
			'onlineProviders.apiKeyHint' => '不需要則留空',
			'onlineProviders.timeoutLabel' => '逾時（秒）',
			'onlineProviders.timeoutDefault' => '10',
			'onlineProviders.timeoutError' => '逾時必須為正數',
			'display.noSource' => '無畫面源',
			'display.imageOnlyMode' => '僅圖像模式 — 視訊已隱藏',
			'display.loading' => '載入中：{name}',
			_ => null,
		} ?? switch (path) {
			'display.failedToLoad' => '載入失敗：{name}',
			'lyrics.noLyrics' => '尚無歌詞',
			'floatingLyrics.noLyrics' => '尚無歌詞',
			'songPicker.selectSongs' => '選擇歌曲',
			'songPicker.selectSong' => '選擇歌曲',
			'songPicker.searchHint' => '搜尋歌曲...',
			'songPicker.noSongsFound' => '找不到歌曲',
			'songPicker.noSongsInLibrary' => '音樂庫中沒有歌曲',
			'songPicker.addSongs' => '新增歌曲',
			'videoRemoval.title' => '移除畫面源',
			'videoRemoval.message' => '畫面源"{videoName}"包含已擷取的音訊源"{audioName}"。是否也要刪除音訊源？',
			'videoRemoval.cancel' => '取消',
			'videoRemoval.keepAudio' => '保留音訊',
			'videoRemoval.removeBoth' => '全部刪除',
			'debug.audioEntriesTitle' => '音訊條目除錯',
			'debug.temporarySongUnitsFound' => '找到臨時歌曲單元：{count}',
			'debug.refresh' => '重新整理',
			'debug.temporarySongUnits' => '臨時歌曲單元',
			'debug.close' => '關閉',
			'debug.showEntries' => '顯示條目',
			'dialogs.confirmModeChange' => '確認模式更改',
			'dialogs.changeMode' => '更改模式',
			'dialogs.discoveringAudioFiles' => '正在探索音訊檔案',
			'dialogs.rescanningAudioFiles' => '正在重新掃描音訊檔案',
			'dialogs.noLibraryLocationsConfigured' => '未設定音樂庫位置',
			'dialogs.errorLoadingLocations' => '載入位置出錯',
			'dialogs.kDefault' => '預設',
			'dialogs.addLocationToStoreMusic' => '新增位置以儲存音樂庫',
			'dialogs.noLocationsTitle' => '未設定音樂庫位置',
			'dialogs.noLocationsMessage' => '新增位置以儲存音樂庫',
			'dialogs.addNestedGroup' => '新增巢狀群組',
			'dialogs.removeGroup' => '移除群組',
			'dialogs.removeGroupQuestion' => '如何移除 "{groupName}"？',
			'dialogs.ungroupKeepSongs' => '取消群組（保留歌曲）',
			'dialogs.removeAll' => '全部移除',
			'dialogs.renameGroup' => '重新命名群組',
			'dialogs.createNestedGroup' => '建立巢狀群組',
			'dialogs.createGroup' => '建立群組',
			'dialogs.selectThumbnail' => '選擇縮圖',
			'dialogs.errorAddingCustomThumbnail' => '新增自訂縮圖時發生錯誤：{error}',
			'dialogs.noResultsEnterSearch' => '未找到結果。請輸入搜尋詞並按搜尋。',
			'dialogs.editProvider' => '編輯',
			'dialogs.deleteProvider' => '刪除',
			'dialogs.providerId' => 'ID: {providerId}',
			'dialogs.providerUrl' => 'URL: {baseUrl}',
			'dialogs.providerApiKey' => 'API 金鑰：•••••••- ',
			'dialogs.deleteSongUnit' => '刪除歌曲單元',
			'dialogs.alsoDeleteConfigFile' => '同時刪除設定檔',
			'dialogs.configFileNote' => '刪除 beadline-*.json 檔案。原始檔案不受影響。',
			'dialogs.deleteOriginalAfterMerge' => '合併後刪除原始歌曲單元',
			'dialogs.deleteItemsConfirm' => '確定要刪除 {count} 項嗎？',
			'dialogs.deletedItems' => '已刪除 {count} 項',
			'dialogs.importComplete' => '匯入完成',
			'dialogs.imported' => '已匯入：{count}',
			'dialogs.skippedDuplicates' => '已略過（重複）：{count}',
			'dialogs.importMore' => '... 還有 {count} 項',
			'dialogs.promotedToSongUnit' => '已將 "{name}" 提升為歌曲單元',
			'dialogs.exportedTo' => '已匯出到 {path}',
			'dialogs.promoted' => '已將 "{displayName}" 提升為歌曲單元',
			'dialogs.resetFailed' => '重設失敗：{error}',
			'dialogs.confirmTitle' => '確認模式更改',
			'dialogs.changeModeButton' => '更改模式',
			'dialogs.migratingConfig' => '正在遷移設定',
			'dialogs.migratingEntryPoints' => '正在遷移進入點檔案...',
			'dialogs.scanningForSongUnits' => '正在掃描歌曲單元...',
			'dialogs.errorScanning' => '掃描發生錯誤：{error}',
			'dialogs.errorClearingAudio' => '清除音訊項目發生錯誤：{error}',
			'dialogs.errorRescanning' => '重新掃描發生錯誤：{error}',
			'dialogs.failedToRename' => '重命名失敗：{error}',
			'dialogs.failedToRemove' => '移除失敗：{error}',
			'dialogs.failedToSetDefault' => '設定預設失敗：{error}',
			'dialogs.migrationError' => '遷移發生錯誤：{error}',
			'dialogs.home.shuffle' => '隨機排序',
			'dialogs.home.rename' => '重新命名',
			'dialogs.home.addNestedGroup' => '新增巢狀群組',
			'dialogs.home.remove' => '移除',
			'dialogs.home.removeGroup' => '移除群組',
			'dialogs.home.removeGroupQuestion' => '如何移除 "{groupName}"？',
			'dialogs.home.ungroupKeepSongs' => '取消群組（保留歌曲）',
			'dialogs.home.removeAll' => '全部移除',
			'dialogs.home.renameGroup' => '重新命名群組',
			'dialogs.home.createNestedGroup' => '建立巢狀群組',
			'dialogs.home.create' => '建立',
			'dialogs.home.createGroup' => '建立群組',
			'dialogs.progressDialogs.discovering' => '正在探索音訊檔案',
			'dialogs.progressDialogs.rescanning' => '正在重新掃描音訊檔案',
			'dialogs.libraryLocationsError.noLocationsConfigured' => '未設定音樂庫位置',
			'dialogs.libraryLocationsError.errorLoading' => '載入位置出錯',
			'dialogs.libraryLocationsError.retry' => '重試',
			'configModeChange.title' => '確認模式更改',
			'configModeChange.description' => '更改設定模式將遷移進入點檔案。這可能需要一些時間。',
			'configModeChange.inPlaceDescription' => '這將在音樂檔案旁邊建立 beadline-*.json 檔案。你的音樂庫將可以在不同裝置間攜帶。',
			'configModeChange.centralizedDescription' => '這將把進入點檔案移動到應用程式資料目錄。你的音樂庫將不再可攜帶。',
			'configModeChange.changeMode' => '更改模式',
			'app_routes.routeNotFound' => '未找到路由：{name}',
			'loading_indicator.percentage' => '{percentage}%',
			'video_removal_prompt.title' => '移除畫面源',
			'video_removal_prompt.message' => '畫面源"{videoName}"包含已擷取的音訊源"{audioName}"。是否也要刪除音訊源？',
			'video_removal_prompt.keepAudio' => '保留音訊',
			'video_removal_prompt.removeBoth' => '全部刪除',
			'library_location_setup_dialog.title' => '選擇音樂庫位置',
			'home_page.renameGroup' => '重新命名群組',
			'song_unit_editor.addedToSources' => '已將 {title} 加入到源',
			'song_unit_editor.aliasHint' => 'title',
			'room.title' => '房間',
			'room.roomSettings' => '房間設定',
			'room.roomPlaylistsEmpty' => '主機尚未分享任何播放清單',
			'room.roomPlaylistEmpty' => '此播放清單中沒有歌曲',
			'room.providedBy' => '由 {name} 提供',
			'room.addPlaylistToQueue' => '將播放清單加入佇列',
			'room.guestLibraries' => '訪客曲庫',
			'room.guestLibrariesDesc' => '允許訪客將他們本地的歌曲和播放清單分享到此房間。',
			'room.guestPolicyDisabled' => '停用',
			'room.guestPolicyEnabled' => '對所有訪客啟用',
			'room.guestPolicyCustom' => '自訂（依訪客選擇）',
			'room.guestPolicyCustomDesc' => '在參與者清單中為單一訪客啟用。',
			'room.permProvideLibrary' => '分享其曲庫',
			'room.permProvideLibraryDesc' => '允許此訪客分享歌曲和播放清單',
			'room.shareMyLibrary' => '將此曲庫分享到房間',
			'room.shareSongs' => '分享歌曲',
			'room.sharePlaylists' => '分享播放清單',
			'room.sharingLibraryStatus' => '已分享 {songs} 首歌曲和 {playlists} 個播放清單',
			'room.notSharingLibrary' => '未分享你的曲庫',
			'room.sharedRoom' => '共享房間',
			'room.myRoom' => '我的房間',
			'room.renameRoom' => '重新命名房間',
			'room.renameRoomHint' => '為此房間輸入新名稱',
			'room.roomRenamed' => '房間已重新命名',
			'room.localPrivate' => '本地（私有）',
			'room.sharingOnLan' => '正在區域網路共享',
			'room.connectedAsParticipant' => '已作為參與者連線',
			'room.shareThisRoom' => '共享此房間',
			'room.roomIsSharedOnLan' => '房間已在區域網路共享',
			'room.allowOthersToJoin' => '允許他人加入',
			'room.viewHostSettings' => '檢視主機房間設定',
			'room.settingsSubtitle' => '設定播放、權限等',
			'room.participants' => '參與者',
			'room.participantsCount' => '{count} 人已連線',
			'room.joinRoom' => '加入房間',
			'room.currentlyConnectedLeave' => '已連線 — 離開後加入另一個',
			'room.connectLan' => '連線到區域網路上的另一個房間',
			'room.shareUrl' => '將此URL分享給其他人',
			'room.roleHost' => '主機',
			'room.roleGuest' => '訪客',
			'room.playbackSection' => '播放',
			'room.playbackManaged' => '播放設定由房間主機管理。',
			'room.lyricsMode' => '歌詞模式',
			'room.displayMode' => '顯示模式',
			'room.lyricsProgressDesc' => '模擬每個字的填充進度',
			'room.countdownDotSize' => '倒計時圓點大小',
			'room.countdownDotSizeDesc' => '倒計時指示器圓點的直徑（像素）',
			'room.lyricFont' => '歌詞字體',
			'room.lyricFontDesc' => '螢幕與投屏畫面中歌詞使用的字體',
			'room.countdownThreshold' => '圓點觸發閾值',
			'room.countdownThresholdDesc' => '歌詞之間最小間隔（秒）以顯示倒計時圓點',
			'room.countdownDisplaySeconds' => '倒計時顯示時長',
			'room.countdownDisplaySecondsDesc' => '下一句歌詞前顯示多少秒的倒計時',
			'room.nextLyricPreviewThreshold' => '下一句歌詞預覽閾值',
			'room.nextLyricPreviewThresholdDesc' => '歌詞間隔超過此值時顯示下一句歌詞預覽（秒）',
			'room.lyricFadeDelay' => '歌詞淡出延遲',
			'room.lyricFadeDelayDesc' => '已完成的歌詞行保持可見的秒數',
			'room.skipIntro' => '跳過前奏',
			'room.skipIntroDesc' => '播放時跳過前奏間奏',
			'room.skipBridge' => '跳過間奏',
			'room.skipBridgeDesc' => '播放時跳過間奏部分',
			'room.skipOutro' => '跳過尾奏',
			'room.skipOutroDesc' => '播放時跳過尾奏間奏',
			'room.breakKeepBeginning' => '間奏保留開頭',
			'room.breakKeepBeginningDesc' => '間奏跳轉前播放的秒數',
			'room.breakKeepEnd' => '間奏保留結尾',
			'room.breakKeepEndDesc' => '跳轉到間奏結束前的秒數',
			'room.deviceRouting' => '裝置播放路由',
			'room.playbackOn' => '播放裝置',
			'room.routingHostOnly' => '僅主機',
			'room.routingAll' => '所有參與者',
			'room.routingCustom' => '自訂裝置',
			'room.defaultPermissions' => '預設參與者權限',
			'room.permAddToQueue' => '加入佇列',
			'room.permAddToQueueDesc' => '允許參與者將歌曲加入佇列',
			'room.permViewLibrary' => '檢視曲庫',
			'room.permViewLibraryDesc' => '允許參與者瀏覽您的曲庫',
			'room.permViewPlaylists' => '檢視播放清單',
			'room.permViewPlaylistsDesc' => '允許參與者瀏覽您的播放清單',
			'room.permControlPlayback' => '控制播放',
			'room.permControlPlaybackDesc' => '允許播放/暫停控制',
			'room.permSkip' => '略過曲目',
			'room.permSkipDesc' => '允許略過上一首/下一首',
			'room.permSeek' => '拖曳進度',
			'room.permSeekDesc' => '允許在曲目內拖曳進度',
			'room.manualConnection' => '手動連線',
			'room.serverUrl' => '伺服器URL',
			'room.enterAccessCode' => '輸入訪問密碼',
			'room.accessCode' => '訪問密碼',
			'room.accessCodeHint' => '未設定密碼時留空',
			'room.incorrectPassword' => '訪問密碼錯誤，請向房主確認密碼。',
			'room.roomRequiresCode' => '該房間需要訪問密碼',
			'room.accessCodeNotSet' => '未設定密碼，任何人可加入',
			'room.accessCodeSet' => '加入需要輸入密碼',
			'room.accessCodeSetAction' => '設定',
			'room.accessCodeChange' => '修改',
			'room.accessCodeClear' => '清除密碼',
			'room.accessCodeSaved' => '訪問密碼已儲存',
			'room.accessCodeCleared' => '訪問密碼已清除',
			'room.connect' => '連線',
			'room.connecting' => '正在連線...',
			'room.nearbyRooms' => '附近的房間',
			'room.lanDiscovery' => '區域網路發現',
			'room.refresh' => '重新整理',
			'room.noNearbyRooms' => '未找到附近的房間。\n請確保其他裝置正在共享其房間。',
			'room.scanQr' => '掃描QR碼',
			'room.scanQrDesc' => '請主機顯示其房間QR碼',
			'room.leaveRoom' => '離開房間',
			'room.connectedTo' => '已連線到 {name}',
			'room.connectedToDesc' => '您目前是此房間的參與者。',
			'room.permissions' => '權限',
			'room.hostFullPerm' => '主機擁有完整權限。',
			'room.skipDisabled' => '主機已停用略過',
			'room.playbackDisabled' => '主機已停用播放控制',
			'room.addDisabled' => '主機已停用將歌曲加入佇列。',
			'room.addHostOnly' => '只能將主機媒體庫中的歌曲加入房間佇列。',
			'room.playlistsRestricted' => '主機已限制播放清單存取。',
			'room.openLocation' => '開啟位置',
			'room.castSection' => '投放',
			'room.castMediaPort' => '媒體伺服器連接埠',
			'room.castMediaPortAutomatic' => '自動（暫時連接埠）',
			'room.castMediaPortPinned' => '固定為連接埠 {port}',
			'room.castMediaPortHint' => '1024–65535',
			'room.castMediaPortHelp' => '除非防火牆阻擋電視取得媒體，否則保持自動。固定到防火牆放行的連接埠，並在防火牆中放行該連接埠的入站連線。',
			'room.castMediaPortInvalid' => '請輸入 1 到 65535 之間的連接埠號',
			'room.castMediaPortSaved' => '媒體連接埠已儲存 — 下次投放生效',
			'export.title' => '匯出影片',
			'export.resolution' => '解析度',
			'export.quality' => '畫質',
			'export.sourceSize' => '原始',
			'export.encoder' => '編碼方式',
			'export.encoderAuto' => '自動（有 GPU 時優先）',
			'export.encoderSoftware' => '軟體',
			'export.encoderHardware' => '硬體（失敗即報錯）',
			'export.previewHint' => '點擊「產生預覽」查看成品',
			'export.renderPreview' => '產生預覽',
			'export.renderingPreview' => '正在產生預覽…',
			'export.export' => '匯出',
			'export.exporting' => '正在匯出…',
			'export.cancel' => '取消',
			'export.save' => '儲存到…',
			'export.savedTo' => '已儲存',
			'export.failed' => '匯出失敗',
			'export.noLocalSource' => '這首歌沒有可匯出的本機影片來源。',
			'export.noLyrics' => '這首歌沒有可燒錄的歌詞。',
			'export.lyricsOff' => '歌詞顯示已關閉。',
			'export.noFont' => '缺少歌詞字體。',
			'export.prepareFailed' => '無法準備這首歌用於匯出。',
			'export.videoSource' => '影片來源',
			'export.audioSource' => '音訊來源',
			'export.lyricSource' => '歌詞來源',
			'export.originalAudio' => '原聲（影片音軌）',
			'export.saveToCache' => '存入影片快取',
			'export.cacheThisSong' => '快取這首歌',
			'export.fromCache' => '來自快取',
			'export.codec' => '編碼',
			'export.codecAvc' => 'AVC (H.264)',
			'export.codecAv1' => 'AV1（即將支援）',
			'videoCache.title' => '影片快取',
			'videoCache.enabled' => '快取渲染影片',
			'videoCache.enabledHint' => '在投放與匯出之間重複使用已燒錄歌詞的影片。',
			'videoCache.auto' => '投放/匯出後自動快取',
			'videoCache.autoHint' => '僅限只有一個本機畫面來源的歌曲。',
			'videoCache.preRenderNext' => '投放時預先渲染後續歌曲',
			'videoCache.preRenderNextHint' => '投放需要 CPU 時自動暫停。',
			'videoCache.preRenderPrefix' => '預先渲染長度',
			'videoCache.maxSize' => '快取上限',
			'videoCache.resolution' => '快取解析度',
			'videoCache.codec' => '編碼',
			'videoCache.unlimited' => '不限',
			'videoCache.sourceSize' => '原始尺寸',
			'videoCache.manage' => '管理快取',
			'videoCache.used' => '已用',
			'videoCache.items' => '項',
			'videoCache.empty' => '還沒有快取影片。',
			'videoCache.emptyHint' => '投放或匯出帶歌詞的歌曲後即可快取。',
			'videoCache.clearAll' => '全部清除',
			'videoCache.clearConfirm' => '刪除所有快取影片？',
			'videoCache.delete' => '刪除',
			'videoCache.cachedAt' => '快取於',
			'videoCache.prefix' => '預讀',
			'videoCache.partial' => '部分',
			'videoCache.av1Soon' => 'AV1（即將支援）',
			_ => null,
		};
	}
}
