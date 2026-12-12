import 'dart:io';
import 'package:flutter/material.dart';

enum Language { automatic, ja, en }

Language resolveLanguage(Language choice, Locale device) {
  if (choice != Language.automatic) return choice;
  final region = device.countryCode;
  final japanese = region == null || region.isEmpty
      ? device.languageCode == 'ja'
      : region == 'JP';
  return japanese ? Language.ja : Language.en;
}

final language = ValueNotifier(Language.automatic);
Language displayLanguage = Language.ja;

String tr(String japanese, String english) =>
    displayLanguage == Language.en ? english : japanese;

String get individualLabel => tr('選択した区間を個別保存…', 'Save Selected Clips…');
String get mergeLabel => tr('選択した区間を1本に結合…', 'Merge & Save…');
String get guideLabel => tr('はじめての使い方', 'Getting Started');
String get helpLabel => tr('ヘルプ', 'Help');

class LanguageSettings {
  LanguageSettings(this.directory);
  final Directory directory;
  File get file =>
      File('${directory.path}${Platform.pathSeparator}language.txt');

  Future<Language> read() async {
    try {
      if (await file.exists()) {
        final value = (await file.readAsString()).trim();
        for (final option in Language.values) {
          if (option.name == value) return option;
        }
      }
    } on IOException {
      return Language.automatic;
    } on FormatException {
      return Language.automatic;
    }
    return Language.automatic;
  }

  Future<void> save(Language choice) async {
    await directory.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(choice.name, flush: true);
    await temp.rename(file.path);
  }
}

Future<Language?> chooseLanguage(BuildContext context) => showDialog<Language>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('言語 / Language'),
        children: [
          for (final option in Language.values)
            SimpleDialogOption(
              onPressed: () => Navigator.pop(context, option),
              child: Row(children: [
                SizedBox(
                    width: 32,
                    child: option == language.value
                        ? const Icon(Icons.check, color: Color(0xff1266ed))
                        : null),
                Expanded(
                    child: Text(switch (option) {
                  Language.automatic => '自動 / Automatic',
                  Language.ja => '日本語',
                  Language.en => 'English',
                })),
              ]),
            ),
        ],
      ),
    );

// Android のエラーは日本語で届くため、診断の段階と理由を英語に変換する。
String platformMessage(String message) {
  if (displayLanguage == Language.ja) return message;
  const translations = {
    '処理中です': 'Operation in progress',
    '解析中です': 'Analysis in progress',
    '保存中です': 'Export in progress',
    '解析の指定が不正です': 'Invalid analysis settings',
    'メモリ不足': 'Out of memory',
    '保存にはAndroid 8以降が必要です': 'Saving requires Android 8 or later',
    '保存先を開けません': 'Cannot open the destination',
    'フォルダ名が不正です': 'Invalid folder name',
    'フォルダ選択画面を開けません': 'Cannot open the folder picker',
    '保存の指定が不正です': 'Invalid export settings',
    '保存先フォルダを作成できませんでした': 'Could not create destination folder',
    '別のフォルダを選んでください': 'Choose another folder',
    '動画の長さを取得できません': 'Cannot read video duration',
    'モデルの取り出し結果が想定と違います': 'Invalid model',
    'モデルを取り出せません': 'Cannot extract model',
    '動画を開けません': 'Cannot open video',
    'まとめる指定が不正です': 'Invalid merge settings',
    '形式がそろっていません：': 'Incompatible formats: ',
    'この形式の音声はまとめられません': 'Unsupported audio format for merging',
    '音声なし': 'No audio',
    ' と ': ' vs ',
    'ビルド4：保存失敗': 'Export failed',
    '1本にまとめる処理で失敗': 'Merge failed',
    '段階：': 'Stage: ',
    '理由：': 'Reason: ',
    '形式：': 'Format: ',
    '種類：': 'Type: ',
    '未取得': 'Unknown',
    '保存先に未完成ファイルが残る場合があります。':
        'An incomplete file may remain at the destination.',
    '引数確認': 'Checking arguments',
    '保存先を開く': 'Opening destination',
    'MP4書き込み準備': 'Preparing MP4',
    '元動画を開く': 'Opening source',
    'トラック形式の確認': 'Checking tracks',
    '形式不明': 'Unknown format',
    'MP4トラック登録': 'Adding MP4 tracks',
    '保存範囲の先頭を検索': 'Seeking to start',
    'バッファ確保': 'Allocating buffer',
    'MP4書き込み開始': 'Starting MP4 output',
    'PCM音声をAACへ変換': 'Converting PCM to AAC',
    '映像・音声データ読み取り': 'Reading media',
    '映像・音声データ書き込み': 'Writing media',
    '次のデータへ移動': 'Advancing to next sample',
    '出力内容確認': 'Checking output',
    'MP4最終処理': 'Finalizing MP4',
    '保存先を閉じる': 'Closing destination',
    '区間': 'Clip ',
    'の先頭を検索': ' seek',
    'の読み取り': ' read',
    'の書き込み': ' write',
    'PCM16以外の音声は未対応です': 'Only PCM16 is supported for PCM audio',
    '音声のサンプルレート・チャンネル数が未対応です': 'Unsupported sample rate or channel count',
    'PCMデータの構造が未対応です': 'Unsupported PCM layout',
    '音声変換がタイムアウトしました': 'Audio conversion timed out',
    '範囲内に音声がありません': 'No audio in range',
    '範囲内に映像がありません': 'No video in range',
    '暗号化動画は未対応です': 'Encrypted video is unsupported',
    '映像トラックがありません': 'No video track',
    '必要なバッファが大きすぎます': 'Buffer size exceeds the limit',
    '未対応の映像形式です': 'Unsupported video format',
    '未対応の音声形式です': 'Unsupported audio format',
    'アクセスが拒否されました': 'Access denied',
    '入出力処理に失敗しました（容量不足とは限りません）': 'Read or write failed',
    '形式・範囲またはAPI引数が受け付けられませんでした': 'Invalid format, range or parameters',
    '動画処理エンジンが処理を完了できませんでした': 'Video processing failed',
    '詳細は診断コードで確認が必要です': 'See diagnostic code for details',
    '（': ' (',
    '）': ')',
  };
  for (final entry in translations.entries) {
    message = message.replaceAll(entry.key, entry.value);
  }
  return message;
}
