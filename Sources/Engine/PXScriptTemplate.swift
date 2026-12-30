import Foundation

/// 内置演示脚本：完全按原版 iPlayer 的 JS API 编写，可直接在编辑器中改。
enum PXScriptTemplate {
    static let demoCode: String = """
    // 同播 SamePlayer 演示脚本
    // 入口：iPlayerMain(number, index, page)
    // 需要修改时直接在 App 内「脚本 → 编辑」里改，改完点“运行”即可。

    async function iPlayerMain(number, index, page) {
        iUI.showHUD('wait', '正在加载…');
        try {
            await wait(600);

            var today = new Date().toLocaleDateString();
            var data = {
                title: '演示片单',
                canPlay: true,
                mutableDuty: false,
                data: [
                    {
                        name: 'Apple 官方示例流（HLS）',
                        plat: 'm3u8',
                        image: 'https://picsum.photos/seed/hls/600/800',
                        address: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/bipbop_adv_example_hevc/master.m3u8',
                        time: today,
                        hot: '1290',
                        type: '1',
                        typeInfo: '免登录',
                        typeColor: '#2F6BFF'
                    },
                    {
                        name: 'Apple 官方示例流（多码率）',
                        plat: 'm3u8',
                        image: 'https://picsum.photos/seed/bipbop/600/800',
                        address: 'https://devstreaming-cdn.apple.com/videos/streaming/examples/img_bipbop_adv_example_fmp4/master.m3u8',
                        time: today,
                        hot: '860',
                        type: '2',
                        typeInfo: '48 小时'
                    },
                    {
                        name: '示例：下级分类',
                        plat: 'folder',
                        address: '',
                        image: 'https://picsum.photos/seed/folder/600/800',
                        time: today,
                        hot: '',
                        pushNext: true,
                        typeInfo: '点我进入二级页'
                    }
                ]
            };

            console.log('页面', number, '索引', index, '分页', page);
            iUI.clearAllHUD();
            iUI.reloadData(data);
        } catch (err) {
            iUI.clearAllHUD();
            iUI.showHUD('error', '脚本异常：' + (err && err.message ? err.message : err));
            console.log('❌ 运行时错误：' + (err && err.stack ? err.stack : err));
        }
    }

    /// 列表点击拦截：可以做二次菜单、提前跳转等
    async function iPlayerDidSelectIndexPath(arg) {
        console.log('点击 number=' + arg.number + ' index=' + arg.index);
    }

    function wait(ms) {
        return new Promise(function (resolve) { setTimeout(resolve, ms); });
    }
    """

    static var demoScript: PXScript {
        PXScript(name: "内置演示", url: "", code: demoCode)
    }

    static let readme: String = """
    1. 脚本用 JavaScript 编写，必须有 async function iPlayerMain(number, index, page)。
    2. 通过 iUI.reloadData({title, canPlay, data:[...]}) 把列表交给客户端渲染。
    3. 每个数据项支持字段：name / plat / image / address / time / hot / type / typeInfo / typeImage / typeColor / pushNext。
    4. 需要加密下发时，把 data 换成字符串，并带上 sign（App 内“脚本 → 密钥”里生成的字符串）。
    5. 需要网络请求用 iNetwork.get(options, callback) / iNetwork.post(...)。
    """
}
