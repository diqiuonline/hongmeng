/*
 * Copyright (c) 2026 Huawei Device Co., Ltd.
 * Licensed under the Apache License, Version 2.0 (the "License");
 * you may not use this file except in compliance with the License.
 * You may obtain a copy of the License at
 *
 *     http://www.apache.org/licenses/LICENSE-2.0
 *
 * Unless required by applicable law or agreed to in writing, software
 * distributed under the License is distributed on an "AS IS" BASIS,
 * WITHOUT WARRANTIES OR CONDITIONS OF ANY KIND, either express or implied.
 * See the License for the specific language governing permissions and
 * limitations under the License.
 */

import { AbilityConstant, Configuration, UIAbility, Want } from '@kit.AbilityKit';
import { hilog } from '@kit.PerformanceAnalysisKit';
import { KeyboardAvoidMode, window } from '@kit.ArkUI';
import { BlocklistPrefs } from '../store/BlocklistPrefs';
import { CookieStore } from '../store/CookieStore';
import { DisplayPrefs } from '../store/DisplayPrefs';
import { PunchPrefs } from '../store/PunchPrefs';
import { KEY_APP_FOREGROUND_SEQ, KEY_PENDING_EXTERNAL_URL } from '../utils/AppConfig';
import { WindowHelper } from '../utils/WindowHelper';

const DOMAIN = 0x0000;
const LOG_TAG = 'LkongApp';

export default class EntryAbility extends UIAbility {
  private handleIncomingWant(want: Want): void {
    const uri = want.uri;
    if (uri !== undefined && uri.length > 0) {
      AppStorage.setOrCreate(KEY_PENDING_EXTERNAL_URL, uri);
    }
  }

  onCreate(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    DisplayPrefs.getInstance().ensureInit(this.context, this.context.config.colorMode).catch(() => {
    });
    PunchPrefs.getInstance().ensureInit(this.context).catch(() => {
    });
    CookieStore.getInstance().ensureInit(this.context).catch(() => {
    });
    BlocklistPrefs.getInstance().ensureInit(this.context).catch(() => {
    });
    this.handleIncomingWant(want);
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onCreate');
  }

  onNewWant(want: Want, _launchParam: AbilityConstant.LaunchParam): void {
    this.handleIncomingWant(want);
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onNewWant');
  }

  onConfigurationUpdate(newConfig: Configuration): void {
    DisplayPrefs.getInstance().onSystemColorModeChanged(newConfig.colorMode);
  }

  onDestroy(): void {
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onDestroy');
  }

  onWindowStageCreate(windowStage: window.WindowStage): void {
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onWindowStageCreate');

    windowStage.loadContent('pages/Index', (err) => {
      if (err.code) {
        hilog.error(DOMAIN, LOG_TAG, 'Failed to load the content. Cause: %{public}s', JSON.stringify(err));
        return;
      }
      try {
        const mainWindow = windowStage.getMainWindowSync();
        WindowHelper.getInstance().setMainWindow(mainWindow);
        WindowHelper.getInstance().applyThemeSystemBar(DisplayPrefs.getInstance().isDarkEffective());
        mainWindow.getUIContext().setKeyboardAvoidMode(KeyboardAvoidMode.RESIZE);
      } catch (winErr) {
        hilog.error(DOMAIN, LOG_TAG, 'Failed to configure main window: %{public}s', JSON.stringify(winErr));
      }
      hilog.info(DOMAIN, LOG_TAG, 'Succeeded in loading the content.');
    });
  }

  onWindowStageDestroy(): void {
    WindowHelper.getInstance().setMainWindow(null);
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onWindowStageDestroy');
  }

  onForeground(): void {
    const prev = AppStorage.get<number>(KEY_APP_FOREGROUND_SEQ);
    AppStorage.setOrCreate(KEY_APP_FOREGROUND_SEQ, (prev === undefined ? 0 : prev) + 1);
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onForeground');
  }

  onBackground(): void {
    hilog.info(DOMAIN, LOG_TAG, '%{public}s', 'Ability onBackground');
  }
}
