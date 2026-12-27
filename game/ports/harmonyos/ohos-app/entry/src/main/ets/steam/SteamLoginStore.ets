// [PAL4_OHOS 路线] 持久化 Steam refresh_token 到应用私有 preferences。
// 原 HUKS AssetStoreKit 实现在真机回读 SECRET 时失败（save login failed: Steam 凭据回读校验失败），
// 导致每次登录都要重新走邮箱验证码/手机令牌，触发 Steam 发信限流。
// 改为应用沙盒内的 preferences（不进云备份、不写明文到外部目录），保证令牌可靠复用。
import { common } from '@kit.AbilityKit';
import { preferences } from '@kit.ArkData';
import { hilog } from '@kit.PerformanceAnalysisKit';

const DOMAIN: number = 0x0000;
const TAG: string = 'PAL4/SteamAuth';
const STORE_NAME: string = 'pal4_steam_login';
const KEY_ACCOUNT: string = 'account';
const KEY_TOKEN: string = 'refresh_token';

export interface SteamCredential {
  account: string;
  // 长期 refresh_token（ClientLogon.access_token 实际使用此令牌）
  token: string;
  // 短期 access_token（仅本次使用，不写盘）
  accessToken?: string;
  // ClientLogon proto 头所需 steamid（仅本次使用，不写盘）
  steamid?: bigint;
}

export class SteamLoginStore {
  private ctx: common.UIAbilityContext;

  constructor(ctx: common.UIAbilityContext) {
    this.ctx = ctx;
  }

  private async store(): Promise<preferences.Preferences> {
    return preferences.getPreferences(this.ctx, STORE_NAME);
  }

  async load(): Promise<SteamCredential | null> {
    try {
      const store = await this.store();
      const token = store.getSync(KEY_TOKEN, '') as string;
      const account = store.getSync(KEY_ACCOUNT, '') as string;
      if (token.length === 0) return null;
      return { account, token };
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'load login failed: %{public}s', String(e));
      return null;
    }
  }

  async save(credential: SteamCredential): Promise<void> {
    const store = await this.store();
    store.putSync(KEY_ACCOUNT, credential.account);
    store.putSync(KEY_TOKEN, credential.token);
    await store.flush();
    const check = await this.load();
    if (!check || check.token !== credential.token) {
      throw new Error('Steam 凭据回读校验失败');
    }
    hilog.info(DOMAIN, TAG, 'refresh token saved account=%{public}s len=%{public}d',
      credential.account, credential.token.length);
  }

  async remove(): Promise<void> {
    try {
      const store = await this.store();
      store.deleteSync(KEY_ACCOUNT);
      store.deleteSync(KEY_TOKEN);
      await store.flush();
    } catch (e) {
      hilog.warn(DOMAIN, TAG, 'remove login failed: %{public}s', String(e));
    }
  }
}
