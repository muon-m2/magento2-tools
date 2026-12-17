<?php
/**
 * "New" admin controller for {Vendor}\{Module} entity {Entity}.
 * Target: {Vendor}/{Module}/Controller/Adminhtml/{Entity}/NewAction.php
 * (class is NewAction because `New` is a reserved word; URL action is /new).
 */
declare(strict_types=1);

namespace {Vendor}\{Module}\Controller\Adminhtml\{Entity};

use Magento\Backend\App\Action;
use Magento\Backend\App\Action\Context;
use Magento\Backend\Model\View\Result\Forward;
use Magento\Backend\Model\View\Result\ForwardFactory;
use Magento\Framework\App\Action\HttpGetActionInterface;

/**
 * Admin "new {Entity}" controller.
 */
class NewAction extends Action implements HttpGetActionInterface
{
    public const ADMIN_RESOURCE = '{Vendor}_{Module}::{entity}';

    /**
     * @param \Magento\Backend\App\Action\Context $context
     * @param \Magento\Backend\Model\View\Result\ForwardFactory $forwardFactory
     */
    public function __construct(
        Context $context,
        private readonly ForwardFactory $forwardFactory,
    ) {
        parent::__construct($context);
    }

    /**
     * Forward to the edit form, which renders empty without an id.
     *
     * @return \Magento\Backend\Model\View\Result\Forward
     */
    public function execute(): Forward
    {
        return $this->forwardFactory->create()->forward('edit');
    }
}
