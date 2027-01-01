package com.starfolio.album

/**
 * 独立的外部选图入口 Activity（继承 [MainActivity] 复用 FlutterEngine 与全部原生桥接）。
 * 通过独立 taskAffinity 与 excludeFromRecents 隔离任务栈，避免打乱后台主相册页面。
 */
class ExternalPickerActivity : MainActivity()
